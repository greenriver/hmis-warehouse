###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

module HmisCsvImporter::Loader
  class LoaderLog < GrdaWarehouseBase
    include HmisCsvImporter::HmisCsv
    include ActionView::Helpers::DateHelper

    self.table_name = 'hmis_csv_loader_logs'
    belongs_to :importer_log, class_name: 'HmisCsvImporter::Importer::ImporterLog', optional: true
    has_many :load_errors
    has_many :row_processing_notes

    def successfully_loaded?
      status.to_s == 'loaded'
    end

    def load_time
      return unless persisted?

      if completed_at && started_at
        seconds = ((completed_at - started_at) / 1.minute).round * 60
        "#{distance_of_time_in_words(seconds)} -#{started_at.strftime('%l:%M %P')} to #{completed_at.strftime('%l:%M %P')}"
      else
        'processing...'
      end
    end
  end
end
