###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

module HmisCsvImporter::HmisCsv
  extend ActiveSupport::Concern
  included do
    def self.loadable_files(version)
      data_lake_module(version).loadable_files
    end

    def self.importable_files(version)
      data_lake_module(version).importable_files
    end

    def self.importable_files_map(version)
      data_lake_module(version).importable_files_map
    end

    # Filenames whose warehouse tables are owned by the HMIS app itself for an
    # HMIS-backed data source (see GrdaWarehouse::DataSource#hmis?). Version
    # modules that don't declare any (2020, 2022, 2024) contribute none.
    def self.hmis_owned_filenames(version)
      mod = data_lake_module(version)
      return [] unless mod.respond_to?(:hmis_owned_filenames)

      mod.hmis_owned_filenames
    end

    def self.data_lake_file_class(module_name:, phase:, name:)
      "#{module_name}::#{phase}::#{name}".constantize
    end

    def loadable_files
      filter_hmis_owned(self.class.loadable_files(@current_version))
    end

    def importable_files
      filter_hmis_owned(self.class.importable_files(@current_version))
    end

    private def filter_hmis_owned(files)
      return files unless data_source&.hmis?

      files.except(*self.class.hmis_owned_filenames(@current_version))
    end

    def self.data_lake_module(version)
      active_data_lake_module = Rails.application.config.hmis_data_lakes[version]
      raise "No data lake module found for version #{version}" if active_data_lake_module.blank?

      active_data_lake_module.constantize
    end

    def importable_file_class(name)
      module_name = self.class.data_lake_module(@current_version)
      self.class.data_lake_file_class(module_name: module_name, phase: 'Importer', name: name)
    end

    # If the table has been partitioned, it needs a compound key
    def conflict_target(source_class)
      return [:id, :importer_log_id] if GrdaWarehouseBase.partitioned?(source_class.table_name)

      [:id]
    end

    def log(message, attachment = nil)
      Rails.logger.info message
      if attachment.present?
        @notifier&.post(text: message, attachments: { text: attachment })
      else
        @notifier&.ping(message)
      end
    end

    def summary_as_log_str(summary)
      cols = summary.values.flat_map(&:keys).uniq
      cols -= ['pp_rps', 'add_rps', 'up_rps']
      headers = cols.map do |col|
        col.gsub('pre_processed', 'pre').
          gsub('total_errors', 'errors').
          gsub('total_flags', 'flags').
          gsub('unchanged', 'un').
          gsub('updated', 'up')
      end
      table = [
        ['File'] + headers,
      ]
      summary.each do |file, info|
        table << [file] + info.values_at(*cols)
      end
      "\n```\n#{ANSI::Table.new table}\n```\n"
    end

    def hash_as_log_str(hash, field_sep: ' ')
      hash.map do |k, v|
        " #{k}: #{v}"
      end.join(field_sep)
    end

    def elapsed_time(total_seconds)
      d = total_seconds / 86_400
      h = total_seconds / 3600 % 24
      m = total_seconds / 60 % 60
      s = total_seconds % 60
      if d >= 1
        format('%id%ih%im%.3fs', d, h, m, s)
      elsif h >= 1
        format('%ih%im%.3fs', h, m, s)
      elsif m >= 1
        format('%im%.3fs', m, s)
      else
        format('%.3fs', s)
      end
    end

    def log_timing(message)
      Rails.logger.debug { "#{message} #{hash_as_log_str log_ids}" }

      phase = message.to_s.gsub(/!$/, '')
      importer_log&.log_phase(phase, started_at: Time.current)

      memory_used = -> { File.read("/proc/#{Process.pid}/status")[/VmRSS:\s+(\d+)/, 1].to_i }
      memory_before = memory_used.call

      ret = nil
      bm = Benchmark.measure do
        ret = send(message)
      end

      memory_after = memory_used.call
      memory_delta = memory_after - memory_before

      cpu_percentage = (bm.total * 100.0 / bm.real).round
      importer_log&.log_phase(phase, cpu_percentage: cpu_percentage, memory_delta: memory_delta, duration: bm.real.round(3))

      log "#{message} completed in #{elapsed_time bm.real} (#{cpu_percentage}% cpu) (#{memory_delta / 1024}MB mem) #{hash_as_log_str log_ids}"
      ret
    end
  end
end
