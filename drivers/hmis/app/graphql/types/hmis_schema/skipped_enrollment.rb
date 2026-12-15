###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

module Types
  class HmisSchema::SkippedEnrollment < Types::BaseObject
    description 'An enrollment that was left open by a bulk exit, with the reason its household was skipped'
    field :enrollment_id, ID, null: false
    field :client_id, ID, null: true
    field :reason, String, null: false

    # object is a Hmis::ClosedProjectEnrollmentsExiter::SkippedEnrollment
  end
end
