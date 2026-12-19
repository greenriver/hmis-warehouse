###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

module HmisCsvImporter::GrdaWarehouse
  module ImportLogExtension
    extend ActiveSupport::Concern

    IMPORT_JOB_CLASS_NAMES = [
      'Importing::HudZip::HmisAutoMigrateJob',
      'Importing::HudZip::FetchAndImportJob',
      'Importing::HudZip::ResumeHmisImportJob',
    ].freeze

    included do
      belongs_to :importer_log, class_name: 'HmisCsvImporter::Importer::ImporterLog', optional: true
      belongs_to :loader_log, class_name: 'HmisCsvImporter::Loader::LoaderLog', optional: true

      def stopped?
        # Compares status strings because retired-version logs share this extension without the predicates.
        (has_attribute?('importer_log_id') && importer_log&.status.to_s == 'cancelled') ||
          (has_attribute?('loader_log_id') && loader_log&.status.to_s == 'cancelled') ||
          false
      end

      # The upload's job row, only when it is one of the import jobs.
      def import_job
        job = upload&.delayed_job
        job if job.present? && JobDetail.new(job).job_name.in?(IMPORT_JOB_CLASS_NAMES)
      end

      def running_import_job
        job = import_job
        job if job.present? && job.failed_at.nil?
      end

      # Ingest has started, so the import can no longer be stopped.
      def past_stop_cutoff?
        cutoff_importer_log&.status.to_s.in?(['importing', 'complete']) == true
      end

      def stoppable_job
        job = running_import_job
        return unless job&.cancellable?
        return if past_stop_cutoff?
        return if cutoff_importer_log&.status.to_s.in?(['paused', 'cancelled'])
        return if has_attribute?('loader_log_id') && loader_log&.status.to_s.in?(['failed', 'cancelled'])

        job
      end

      # The importer log is linked to the import log only when the import ends, so a running import
      # is read through the loader log, which links to it as soon as the importer starts.
      private def cutoff_importer_log
        return importer_log if has_attribute?('importer_log_id') && importer_log.present?
        return unless has_attribute?('loader_log_id')

        loader_log.try(:importer_log)
      end

      def stop_requested?
        running_import_job&.cancellation_requested_at.present?
      end

      def import_time(details: false)
        return unless persisted?

        if completed_at.present?
          return 'Stopped' if stopped?
          return 'Paused for review' if has_attribute?('importer_log_id') && importer_log&.paused?
          return 'failed' if has_attribute?('loader_log_id') && loader_log&.status.to_s == 'failed'

          seconds = ((completed_at - created_at) / 1.minute).round * 60
          "#{distance_of_time_in_words(seconds)} -#{created_at.strftime('%l:%M %P')} to #{completed_at.strftime('%l:%M %P')}"
        elsif upload.present?
          upload.import_time(details: details)
        else
          return 'failed' if updated_at < 2.days.ago

          'processing...'
        end
      end

      # Logs written before FY2026 have no version; infer it from the loader class names in files.
      def hmis_csv_version(log = importer_log)
        return log.version if log&.version.present?

        klass_name = files.first.first
        if klass_name.include?('TwentyTwentyFour::')
          '2024'
        elsif klass_name.include?('TwentyTwentyTwo::')
          '2022'
        elsif klass_name.include?('TwentyTwenty::')
          '2020'
        else
          raise "Unknown Importer: #{klass_name}"
        end
      end

      # Only importers still supported (MINIMUM_IMPORT_VERSION and newer) can resume a paused import.
      # Reads the stored version because inference from files raises on older logs with empty or unknown files.
      def resumable?
        return false unless importer_log&.paused?

        importer_log.version.to_i >= ::Importers::HmisAutoMigrate::MINIMUM_IMPORT_VERSION
      end
    end
  end
end
