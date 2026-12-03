###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

module ClientAccessControl
  # Pairwise covering array: every pair of values across these settings appears in at least one
  # row. Smoke-tests the config interactions in 24 runs instead of the full product of 192.
  # spec/config_variation_pairs_spec.rb fails if a row edit or a new value leaves a pair uncovered.
  #
  # Trade-off: combinations of three or more specific values are not guaranteed to run. That is
  # safe while app code reads these settings one or two at a time. If code starts branching on
  # three or more of them together, append a row for that combination; extra rows are allowed.
  module ConfigVariationPairs
    KEYS = [
      :cas_available_method,
      :consent_visible_to_all,
      :expose_coc_code,
      :health_priority_age,
      :multi_coc_installation,
    ].freeze

    ROWS = [
      [:cas_flag, false, true, 0, false],
      [:cas_flag, true, false, 20, false],
      [:cas_flag, true, true, 65, true],
      [:chronic, true, true, 0, true],
      [:chronic, false, false, 20, true],
      [:chronic, false, true, 65, false],
      [:hud_chronic, true, false, 0, false],
      [:hud_chronic, false, false, 20, true],
      [:hud_chronic, false, true, 65, false],
      [:release_present, false, false, 0, true],
      [:release_present, true, true, 20, true],
      [:release_present, true, false, 65, false],
      [:active_clients, true, false, 0, false],
      [:active_clients, false, false, 20, true],
      [:active_clients, false, true, 65, false],
      [:project_group, true, false, 0, false],
      [:project_group, true, true, 20, true],
      [:project_group, false, true, 65, false],
      [:boston, false, false, 0, true],
      [:boston, false, true, 20, false],
      [:boston, true, false, 65, false],
      [:ce_with_assessment, false, true, 0, false],
      [:ce_with_assessment, true, true, 20, true],
      [:ce_with_assessment, true, false, 65, false],
    ].freeze

    # Every value each setting can take. The guard spec checks ROWS against these.
    def self.values_by_key
      {
        cas_available_method: ::GrdaWarehouse::Config.available_cas_methods.values,
        consent_visible_to_all: [true, false],
        expose_coc_code: [true, false],
        health_priority_age: [0, 20, 65],
        multi_coc_installation: [true, false],
      }
    end

    # Returns new, unfrozen hashes. The specs' before(:all) writes
    # variation[:cas_sync_project_group_id] for :project_group and :boston, so don't freeze them.
    def self.variations
      ROWS.map { |row| KEYS.zip(row).to_h }
    end
  end
end
