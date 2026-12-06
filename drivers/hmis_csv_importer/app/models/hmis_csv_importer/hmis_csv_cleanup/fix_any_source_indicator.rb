###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

module HmisCsvImporter::HmisCsvCleanup
  # Abstract base for opt-in, off-by-default pre-ingest cleanups that set one *FromAnySource indicator
  # to 1 on staging rows for the current importer_log when one of its sources is 1.
  # Subclasses define .indicator, .enable, and .description.
  class FixAnySourceIndicator < Base
    def cleanup!
      Hmis::Hud::DataIntegrity::AnySourceIndicatorFixer.run!(
        scope: income_benefit_source.where(importer_log_id: @importer_log.id),
        indicator: self.class.indicator,
        conflict_target: conflict_target(income_benefit_source),
      )
    end

    def income_benefit_source
      importable_file_class('IncomeBenefit')
    end

    def self.indicator
      raise NotImplementedError, "#{name} must define indicator"
    end

    def self.enable
      raise NotImplementedError, "#{name} must define enable"
    end

    # Runs before FixMissingTotalMonthlyIncome, which only fills totals where IncomeFromAnySource = 1.
    def self.run_order
      -1
    end
  end
end
