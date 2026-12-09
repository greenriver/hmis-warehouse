###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

module Types
  class HmisSchema::SkippedHousehold < Types::BaseObject
    description 'A household that was left open by a bulk exit, with the reason it was skipped'
    field :household_id, ID, null: false
    field :short_household_id, String, null: false
    field :reason, String, null: false

    # object is a Hmis::ClosedProjectEnrollmentsExiter::SkippedHousehold

    def short_household_id
      Hmis::Hud::Household.short_id(object.household_id)
    end
  end
end
