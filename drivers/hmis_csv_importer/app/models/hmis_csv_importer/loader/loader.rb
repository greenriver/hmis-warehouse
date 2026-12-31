###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'zip'
require 'csv'
require 'charlock_holmes'

# Assumptions:
# The import is authoritative for the date range specified in the Export.csv file
# The import is authoritative for the projects specified in the Project.csv file
# There's no reason to have client records with no enrollments
# All tables that hang off a client also hang off enrollments

# reload!; HmisCsvImporter::Loader::Loader.new(data_source_id: 90, debug: true, remove_files: false).load!

module HmisCsvImporter::Loader
  # @see docs/features/warehouse/hmis-csv-importer.md
  class Loader
    include TsqlImport
    include NotifierConfig
    include HmisCsvImporter::HmisCsv
    include ExternalFileUtils

    attr_accessor :import, :range, :data_source, :loader_log, :limit_projects, :current_version

    # Prepare a loader for HmisCsvImporter CSVs
    # in the directory `file_path`
    # and attribute the data to data_source_id a GrdaWarehouse::DataSource#id.
    #
    # debug: no longer used
    # remove_files: The directory will be removed after calling #load!
    # deidentified: Passed to HmisCsvImporter::Importer::Importer when #import! is called
    def initialize( # rubocop:disable Metrics/ParameterLists
      data_source_id:,
      file_path: File.join('tmp', 'hmis_import'),
      debug: true,
      remove_files: true,
      deidentified: false,
      limit_projects: false,
      post_processor: nil,
      project_cleanup: true,
      stop_version: nil,
      dry_run: false,
      source_id_override: false
    )
      raise ArgumentError, 'file_path must be a directory containing HMIS csv data' unless File.directory?(file_path)

      setup_notifier('HMIS CSV Loader')
      @data_source = GrdaWarehouse::DataSource.find(data_source_id.to_i)
      @file_path = file_path
      @debug = debug
      @remove_files = remove_files
      @deidentified = deidentified
      @loader_log = build_loader_log(data_source: data_source)
      @limit_projects = limit_projects
      @post_processor = post_processor
      @project_cleanup = project_cleanup
      @current_version = Importers::HmisAutoMigrate.calculate_current_version(@file_path)
      @stop_version = stop_version
      @loader_log.version = @current_version
      @dry_run = dry_run
      @source_id_override = source_id_override
    end

    attr_accessor :active_job

    def load!(import_log = nil)
      start_load
      @import_log = import_log
      begin
        ensure_file_naming
        @export = load_export_file
        error = export_file_error
        return complete_load(status: :failed, failure_message: error) if error

        load_source_files!
        complete_load(status: :loaded)
      rescue ApplicationJob::JobCancelled
        complete_load(status: :cancelled)
        raise
      rescue StandardError => e
        complete_load(status: :failed, err: e)
        # Make sure we see these in CI
        raise e if Rails.env.test?
      ensure
        remove_import_files if @remove_files
      end
    end

    def import!(import_log = nil)
      # run the load step if we haven't yet
      load!(import_log) unless @loader_log.status.to_s.in? ['failed', 'loaded']

      return unless @loader_log.successfully_loaded?

      # puts summary_as_log_str(@loader_log.summary)
      @importer = importer_class.new(
        loader_id: @loader_log.id,
        data_source_id: data_source.id,
        debug: @debug,
        deidentified: @deidentified,
        project_cleanup: @project_cleanup,
        dry_run: @dry_run,
      )

      @importer.active_job = active_job
      @importer.import!(import_log)
      # puts summary_as_log_str(importer_log.summary)
    end

    def importer_log
      @importer&.importer_log
    end

    def self.expiring_models
      loadable_files.values.filter do |model|
        !model.name.demodulize.in?(['Export', 'Project'])
      end
    end

    private def load_export_file
      begin
        @export ||= loadable_files['Export.csv'].load_from_csv(
          file_path: @file_path,
          data_source_id: data_source.id,
        )
      rescue Errno::ENOENT
        log('No valid Export.csv file found')
      end
      return unless @export&.valid?

      @export
    end

    private def header_valid?(line, klass)
      return false unless line.present?

      incoming_headers = line&.map(&:to_s)
      return false unless incoming_headers.count(&:blank?).zero?

      incoming_headers = line&.map(&:to_s)&.map(&:downcase)&.map(&:to_sym)
      hud_headers = klass.hud_csv_headers.map(&:downcase)
      hud_headers.sort == incoming_headers.sort
    end

    private def header_invalid?(headers, klass)
      ! header_valid?(headers, klass)
    end

    private def export_id_addition
      @export_id_addition ||= @range.start.strftime('%Y%m%d')
    end

    private def expand(file_path:)
      Rails.logger.info "Expanding #{file_path}"
      Zip::File.open(file_path) do |zipped_file|
        zipped_file.each do |entry|
          Rails.logger.info entry.name
          entry.extract(File.basename(entry.name), destination_directory: @local_path)
        end
      end
      FileUtils.rm(file_path)
    end

    private def encoding_detector
      @encoding_detector ||= CharlockHolmes::EncodingDetector.new
    end

    private def check_cancellation!
      active_job&.check_cancellation!
    end

    private def load_source_files!
      check_cancellation!
      @loader_log.update(status: :loading)

      @current_version = Importers::HmisAutoMigrate.apply_migrations(@file_path, @notifier, stop_version: @stop_version)
      @loader_log.version = @current_version

      # Summary needs to reflect the final version
      loadable_files.each_key do |file_name|
        setup_summary(file_name)
      end

      # UnlinkedRecordFilter logs the rows it discards, so it should see the original
      # PersonalID/ProjectID values, not the ones HudKeyRemapper hashes.
      UnlinkedRecordFilter.filter!(@file_path, loadable_files, @loader_log) if UnlinkedRecordFilter.checked?(data_source)

      # Digests the vendor's EnrollmentID/PersonalID, so it must run before HudKeyRemapper
      # hashes them; HudKeyRemapper then hashes the new CurrentLivingSitID like any hud_key.
      CurrentLivingSitIdRegenerator.regenerate!(@file_path, loadable_files, @loader_log) if CurrentLivingSitIdRegenerator.checked?(data_source)

      # ProjectFilter must run against the same PersonalID/ProjectID values already in the
      # warehouse, so it has to see the CSVs after HudKeyRemapper hashes them, not before.
      remap_source_id = @export[:SourceID] if HudKeyRemapper.checked?(data_source)
      HudKeyRemapper.remap!(@file_path, loadable_files, remap_source_id) if remap_source_id

      ProjectFilter.filter(@file_path, @data_source.id, @post_processor, remap_source_id: remap_source_id) if @limit_projects

      loadable_files.each do |file_name, klass|
        check_cancellation!
        source_file_path = File.join(@file_path, file_name)
        next unless File.file?(source_file_path)

        encoding = AutoEncodingCsv.detect_encoding(source_file_path)
        self.class.fix_bad_line_endings(source_file_path, encoding)
        File.open(source_file_path, 'r', encoding: encoding) do |file|
          load_source_file_pg(read_from: file, klass: klass, original_file_path: source_file_path)
        end
      end
    end

    private def importer_class
      HmisCsvImporter::Importer::Importer
    end

    private def load_source_file_pg(read_from:, klass:, original_file_path:)
      raise 'data_source.id must be set' unless data_source.id.present?
      raise '@loader_log.id must be set' unless @loader_log.id.present?
      raise '@loaded_at must be set' unless @loaded_at.present?

      file_name = original_file_path
      base_name = File.basename(file_name)

      Rails.logger.debug do
        "Loading #{base_name} into #{klass.table_name} #{hash_as_log_str({ loader_id: @loader_log.id })}"
      end

      meta_data_names = ['data_source_id', 'loader_id', 'loaded_at']
      meta_data = [data_source.id, @loader_log.id, @loaded_at.iso8601]

      header_row = CSV.parse_line(
        read_from,
        liberal_parsing: true,
        strip: true,
      )
      # we are transforming the incoming CSV
      # to have only the columns we expect
      # in a known order
      mapping_status, col_mapping = *clean_header_row(header_row, klass, file_name)
      if mapping_status == :ok
        pg_cols = col_mapping + meta_data_names
      elsif mapping_status == :mapped
        extra_cols = header_row - header_row.values_at(*col_mapping.values)
        if extra_cols.present?
          msg = "Found extra columns and ignoring them: #{extra_cols}"
          add_error(file_path: original_file_path, message: msg, line: 0)
        end
        pg_cols = col_mapping.keys + meta_data_names
      else
        return # cannot continue clean_header_row logged its reason
      end

      col_list = pg_cols.map { |c| klass.connection.quote_column_name(klass.column_name_for_import(c)) }.join(',')
      expect_col_count = pg_cols.size
      copy_sql = <<~SQL.strip
        COPY #{klass.quoted_table_name} (#{col_list})
        FROM STDIN
        WITH (FORMAT csv,HEADER,QUOTE '"',DELIMITER ',', NULL '')
      SQL

      lines_loaded = nil
      total_lines = nil
      row_errors = []

      # SLOW_CHECK; klass.connection.transaction do
      bm = Benchmark.measure do
        pg_conn = klass.connection.raw_connection
        pg_result = pg_conn.copy_data copy_sql do
          read_from.rewind
          begin
            parser = CSV.new(
              read_from,
              headers: false,
              liberal_parsing: true,
              skip_blanks: true,
            )
            parser.each do |row|
              values = if mapping_status == :mapped
                row.values_at(*col_mapping.values)
              else
                row
              end
              values += (parser.lineno == 1 ? meta_data_names : meta_data)
              # There were excess columns, probably due to an unquoted comma
              if values.size > expect_col_count
                row_errors << {
                  file_name: base_name,
                  message: 'Too many columns found',
                  details: "Line number: #{parser.lineno}",
                  source: row.to_csv,
                }
              elsif values.size < expect_col_count
                row_errors << {
                  file_name: base_name,
                  message: 'Too few columns found',
                  details: "Line number: #{parser.lineno}",
                  source: row.to_csv,
                }
              elsif values.first.blank?
                row_errors << {
                  file_name: base_name,
                  message: 'Primary key is blank',
                  details: "Line number: #{parser.lineno}",
                  source: row.to_csv,
                }
              else
                csv_data = values.to_csv
                pg_conn.put_copy_data csv_data
              end
            end
          ensure
            # Remove header from count
            total_lines = parser.lineno - 1
            parser&.close
          end
          # SLOW_CHECK; data = copy_cols.zip(row + meta_data).to_h
          # SLOW_CHECK;  klass.create! data
        end
        if row_errors.any?
          @loader_log.load_errors.import(row_errors)
          row_errors.group_by { |e| e[:message] }.each do |message, errors|
            log("#{base_name}: #{message} on #{errors.count} lines")
          end
          @loader_log.summary[base_name]['total_errors'] += row_errors.size
        end
        lines_loaded = pg_result.cmd_tuples
      end
      # SLOW_CHECK; end

      @loader_log.summary[base_name].tap do |stat|
        stat['total_lines'] = total_lines
        stat['secs'] = bm.real.round(3)
        stat['cpu'] = "#{(bm.total * 100 / bm.real).round}%"
        if lines_loaded.positive?
          stat['lines_loaded'] = lines_loaded
          stat['rps'] = (lines_loaded / bm.real).round
        end
        Rails.logger.debug do
          # line_loaded comes from pg directly, if we don't trust it we can go back for a count
          # if lines_loaded > 1
          #   scope = klass.where(data_source_id: data_source.id, loader_id: @loader_log.id)
          #   scope = scope.with_deleted if klass.respond_to?(:with_deleted)
          #   stat['verified'] = scope.count
          # end
          " Loaded #{base_name} #{hash_as_log_str({ loader_id: @loader_log.id }.merge(stat))}"
        end
      end
    rescue PG::Error => e
      add_error(file_path: original_file_path, message: e.message, line: lines_loaded)
    end

    # Deal with incoming CSV that:
    # - has extra columns,
    # - is in the wrong order
    # - uses different capitalization
    # returns a mapping from the expected name
    # to the column index (zero-based) in the source
    #
    # ```ruby
    # status, mapping = clean_header_row(source_csv_headers, ....)
    # db_columns = mapping.keys
    # CVS.foreach(...) do |row|
    #   db_values = row.values_at(*db_columns.values)
    #   ...
    # end
    # ```
    private def clean_header_row(source_headers, klass, file_path)
      if source_headers.none?
        add_error(file_path: file_path, message: 'No header row found', line: 1)
        return [:missing]
      end
      csv_header_names = klass.hud_csv_headers(version: @stop_version)
      valid_headers = source_headers.map(&HEADER_NORMALIZER) == csv_header_names.map(&HEADER_NORMALIZER)

      return [:ok, csv_header_names.map(&:to_s)] if valid_headers

      mapping = {}
      missing_cols = []
      csv_header_names.each do |expected_col|
        if (col_idx = source_headers.find_index { |csv_col| expected_col.to_s.downcase.strip == csv_col.to_s.downcase.strip })
          mapping[expected_col.to_s] = col_idx
        else
          missing_cols << expected_col
        end
      end
      if missing_cols.present?
        add_error(file_path: file_path, message: "Header row for #{klass.name} missing expected columns: #{missing_cols.join ','}", line: 1)
        return [:missing_col, mapping]
      end
      # 10/4/2021 Don't treat header order as an error
      # add_error(file_path: file_path, message: "Header row for #{klass.name} order incorrect all headers found. Used mapping: #{mapping.inspect}", line: 1)
      return [:mapped, mapping]
    end
    HEADER_NORMALIZER = ->(s) { s.to_s.downcase }

    private def remove_import_files
      Rails.logger.info "Removing #{@file_path}"
      FileUtils.rm_rf(@file_path) if File.directory?(@file_path)
    end

    private def build_loader_log(data_source:)
      HmisCsvImporter::Loader::LoaderLog.create!(
        data_source_id: data_source.id,
        started_at: Time.current,
        status: :started,
        summary: {}, # Initialize empty summary hash
      )
    end

    # Returns a message when Export.csv stops the import, nil when loading may proceed.
    private def export_file_error
      if @export.blank?
        log('Exiting, failed to find a valid Export record')
        return 'Import stopped: Export.csv was missing or invalid. No data was loaded.'
      end
      source_id = @export[:SourceID]
      if @source_id_override
        log("SourceID check overridden: Export.csv SourceID '#{source_id}', data source source_id '#{data_source.source_id}'")
        return
      end
      return if data_source.source_id.blank? || data_source.source_id.casecmp(source_id)&.zero?

      file_id = source_id.presence&.to_s&.truncate(64) || '(blank)'
      ds_id = data_source.source_id.to_s.truncate(64)
      msg = "Import stopped: SourceID '#{file_id}' in Export.csv does not match SourceID '#{ds_id}' on the data source. No data was loaded."
      setup_summary('Export.csv')
      @loader_log.summary['Export.csv']['total_lines'] = 1
      add_error(file_path: File.join(@file_path, 'Export.csv'), message: msg, line: '')
      msg
    end

    private def correct_file_names
      @correct_file_names ||= loadable_files.keys.map { |m| [m.downcase, m] }
    end

    private def ensure_file_naming
      file_path = @file_path
      Dir.each_child(file_path) do |filename|
        correct_file_name = correct_file_names.detect { |f, _| f == filename.downcase }&.last
        next unless correct_file_name.present? && correct_file_name != filename

        # Ruby complains if the files only differ by case, so we'll move it twice
        tmp_name = "tmp_#{filename}"
        FileUtils.mv(File.join(file_path, filename), File.join(file_path, tmp_name))
        FileUtils.mv(File.join(file_path, tmp_name), File.join(file_path, correct_file_name))
      end
    end

    private def log_ids
      { data_source_id: data_source.id, loader_id: @loader_log.id }
    end

    private def start_load
      @loaded_at = Time.current
      log("Starting load for #{hash_as_log_str(log_ids)}.")
    end

    # err is logged only. failure_message must be text the loader wrote itself; it is shown on the import log page.
    private def complete_load(status:, err: nil, failure_message: nil)
      elapsed = Time.current - @loaded_at
      @loader_log.update(
        completed_at: Time.current,
        status: status,
      )
      status = "#{status} error:#{err}" if err
      log("Completed loading in #{elapsed_time(elapsed)} #{hash_as_log_str(log_ids)}. status:#{status} #{summary_as_log_str(@loader_log.summary)}")
      attributes = {
        loader_log: loader_log,
        files: loadable_files.transform_values(&:name).invert.to_a,
      }
      attributes[:import_errors] = [{ 'message' => failure_message }] if failure_message.present?
      @import_log&.update(attributes)
    end

    private def setup_summary(file)
      @loader_log.summary ||= {}
      @loader_log.summary[file] ||= {
        'total_lines' => 0,
        'lines_loaded' => 0,
        'total_errors' => 0,
        'total_discarded' => 0,
      }
    end

    private def add_error(file_path:, message:, line:)
      file_name = File.basename(file_path)
      @loader_log.load_errors.create(
        file_name: file_name,
        message: "Error in #{file_name}",
        details: message,
        source: line,
      )
      log(message)
      @loader_log.summary[file_name]['total_errors'] += 1
    end
  end
end
