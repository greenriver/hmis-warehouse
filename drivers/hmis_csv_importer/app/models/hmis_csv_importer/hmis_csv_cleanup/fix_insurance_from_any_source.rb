###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

module HmisCsvImporter::HmisCsvCleanup
  class FixInsuranceFromAnySource < FixAnySourceIndicator
    def self.indicator
      :InsuranceFromAnySource
    end

    def self.description
      "Set InsuranceFromAnySource to Yes when any health insurance source is Yes, including when it was No, Client doesn't know, Client prefers not to answer, or Data not collected."
    end

    def self.enable
      {
        import_cleanups: {
          'IncomeBenefit': ['HmisCsvImporter::HmisCsvCleanup::FixInsuranceFromAnySource'],
        },
      }
    end
  end
end
