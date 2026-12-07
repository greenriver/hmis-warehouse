###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

module HmisCsvImporter::HmisCsvCleanup
  class FixBenefitsFromAnySource < FixAnySourceIndicator
    def self.indicator
      :BenefitsFromAnySource
    end

    def self.description
      "Set BenefitsFromAnySource to Yes when any non-cash benefit source is Yes, including when it was No, Client doesn't know, Client prefers not to answer, or Data not collected."
    end

    def self.enable
      {
        import_cleanups: {
          'IncomeBenefit': ['HmisCsvImporter::HmisCsvCleanup::FixBenefitsFromAnySource'],
        },
      }
    end
  end
end
