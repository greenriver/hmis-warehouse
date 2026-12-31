###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

module Importing::HudZip
  # @see docs/features/warehouse/hmis-csv-importer.md
  class HmisAutoMigrateJob < BaseJob
    queue_as ENV.fetch('DJ_IMPORT_EXPORT_QUEUE_NAME', :import_export)
    WAIT_MINUTES = 15

    def self.interruptible?
      true
    end

    def self.stoppable_import?
      true
    end

    def supports_idempotent_retry?
      false
    end

    def perform(upload_id:, data_source_id:, deidentified: false, allowed_projects: false, stop_version: nil, dry_run: false, source_id_override: false)
      data_source = GrdaWarehouse::DataSource.find(data_source_id)
      raise "Data source #{data_source_id} is not importable" unless data_source.importable?

      lock_obtained = nil
      GrdaWarehouse::DataSource.with_advisory_lock(advisory_lock_name(data_source_id), timeout_seconds: 60) do
        importer = Importers::HmisAutoMigrate::UploadedZip.new(
          data_source_id: data_source_id,
          upload_id: upload_id,
          deidentified: deidentified,
          allowed_projects: allowed_projects,
          stop_version: stop_version,
          dry_run: dry_run,
          source_id_override: source_id_override,
        )
        importer.active_job = self
        importer.import!
        lock_obtained = true
      end

      # when this exits, it will remove the current job from the queue, so add a new one to replace it
      requeue_at(Time.current + WAIT_MINUTES.minutes, "Import of Data Source: #{data_source_id} already running...re-queuing job for #{WAIT_MINUTES} minutes from now") unless lock_obtained
    end

    private def advisory_lock_name(data_source_id)
      GrdaWarehouse::DataSource.import_advisory_lock_name(data_source_id)
    end
  end
end
