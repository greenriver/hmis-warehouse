###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

module Types
  class HmisSchema::SkippedHousehold < Types::BaseObject
    description 'A household that was left open by a bulk exit, with the reason it was skipped'
    field :household_id, ID, null: true
    field :short_household_id, String, null: true
    field :enrollment_id, ID, null: true, description: 'Set only for an enrollment with no Household ID, which also has a null householdId'
    field :reason, String, null: false

    # object is a Hmis::ClosedProjectEnrollmentsExiter::SkippedHousehold

    def short_household_id
      return unless object.household_id

      Hmis::Hud::Household.short_id(object.household_id)
    end
  end
end
