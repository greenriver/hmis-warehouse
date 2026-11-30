###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

module HmisCsvTwentyTwenty::GrdaWarehouse
  module ImportLogExtension
    extend ActiveSupport::Concern

    included do
      belongs_to :importer_log, class_name: 'HmisCsvTwentyTwenty::Importer::ImporterLog', optional: true
      belongs_to :loader_log, class_name: 'HmisCsvTwentyTwenty::Loader::LoaderLog', optional: true

      def import_time(details: false)
        return unless persisted?

        if completed_at.present?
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
    end
  end
end
