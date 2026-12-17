###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

module HmisCsvTwentyTwenty::Loader
  class LoaderLog < GrdaWarehouseBase
    include ActionView::Helpers::DateHelper

    self.table_name = 'hmis_csv_loader_logs'
    has_many :load_errors

    def load_time
      return unless persisted?

      if completed_at && started_at
        seconds = ((completed_at - started_at) / 1.minute).round * 60
        distance_of_time_in_words(seconds)
      else
        'processing...'
      end
    end
  end
end
