###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

module Importing::HudZip
  # @see docs/features/warehouse/hmis-csv-importer.md
  class ResumeHmisImportJob < BaseJob
    queue_as ENV.fetch('DJ_LONG_QUEUE_NAME', :long_running)
    WAIT_MINUTES = 15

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

    def max_attempts
      1
    end

    private def resume(import)
      importer_log = HmisCsvImporter::Importer::ImporterLog.find(import.importer_log_id)
      # Checked again under the lock: a later import may have completed after the resume was queued.
      if importer_log.superseded_by_later_import?
        importer_log.update!(status: :paused)
        return
      end

      import.update!(completed_at: nil)
      importer = HmisCsvImporter::Importer::Importer.new(
        loader_id: import.loader_log.id,
        data_source_id: import.data_source_id,
      )
      importer.importer_log = importer_log
      importer.resume!
      # The importer only updates its own log on resume; nothing else sets the import's completed_at.
      import.update!(completed_at: Time.current) if importer_log.reload.status.to_s == 'complete'
    end
  end
end
