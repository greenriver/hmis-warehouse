###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

module HmisCsvImporter::HmisCsvCleanup
  class FixIncomeFromAnySource < FixAnySourceIndicator
    def self.indicator
      :IncomeFromAnySource
    end

    def self.description
      "Set IncomeFromAnySource to Yes when any income source is Yes with a monthly amount above $0, including when it was No, Client doesn't know, Client prefers not to answer, or Data not collected. Enable the missing TotalMonthlyIncome cleanup too, to fill in the total for these records."
    end

    def self.enable
      {
        import_cleanups: {
          'IncomeBenefit': ['HmisCsvImporter::HmisCsvCleanup::FixIncomeFromAnySource'],
        },
      }
    end
  end
end
