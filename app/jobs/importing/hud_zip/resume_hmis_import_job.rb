###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

module Importing::HudZip
  # @see docs/features/warehouse/hmis-csv-importer.md
  class ResumeHmisImportJob < BaseJob
    queue_as ENV.fetch('DJ_IMPORT_EXPORT_QUEUE_NAME', :import_export)
    WAIT_MINUTES = 15

    # A cancel can discard this job before resume runs (check_halt_status!), leaving the log resuming
    # with nothing to finish it. Put it back to paused so it can be resumed again.
    after_discard do |job, _error|
      import = GrdaWarehouse::ImportLog.find_by(id: job.arguments.first[:import_id].to_i)
      HmisCsvImporter::Importer::ImporterLog.where(id: import.importer_log_id, status: 'resuming').update_all(status: 'paused') if import&.importer_log_id
    end

    def perform(import_id:)
      import = GrdaWarehouse::ImportLog.find(import_id.to_i)
      data_source_id = import.data_source_id

      lock_obtained = nil
      GrdaWarehouse::DataSource.with_advisory_lock(GrdaWarehouse::DataSource.import_advisory_lock_name(data_source_id), timeout_seconds: 60) do
        resume(import)
        lock_obtained = true
      end

      # when this exits, it will remove the current job from the queue, so add a new one to replace it
      requeue_at(Time.current + WAIT_MINUTES.minutes, "Import of Data Source: #{data_source_id} already running...re-queuing resume for #{WAIT_MINUTES} minutes from now") unless lock_obtained
    end

    def self.interruptible?
      true
    end

    def self.stoppable_import?
      true
    end

    def max_attempts
      1
    end

    private def resume(import)
      importer_log = HmisCsvImporter::Importer::ImporterLog.find(import.importer_log_id)
      return unless importer_log.resuming?

      import.upload&.update!(delayed_job_id: provider_job_id) if provider_job_id.present?
      import.update!(completed_at: nil)
      importer = HmisCsvImporter::Importer::Importer.new(
        loader_id: import.loader_log.id,
        data_source_id: import.data_source_id,
      )
      importer.importer_log = importer_log
      importer.active_job = self
      importer.resume!
      # The importer only updates its own log on resume; nothing else sets the import's completed_at.
      import.update!(completed_at: Time.current) if importer_log.reload.status.to_s == 'complete'
    rescue ApplicationJob::JobCancelled
      import.update!(completed_at: Time.current)
      raise
    end
  end
end
