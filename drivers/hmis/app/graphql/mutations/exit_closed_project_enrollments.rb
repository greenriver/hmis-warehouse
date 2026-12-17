###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

module Mutations
  class ExitClosedProjectEnrollments < CleanBaseMutation
    description 'Exit all open households in a closed project on the project operating end date. Households that cannot be exited are left open, and their open enrollments are returned with a reason.'
    argument :project_id, ID, required: true

    field :project, Types::HmisSchema::Project, null: true
    field :exited_household_count, Integer, null: true
    field :exited_enrollment_count, Integer, null: true
    field :skipped_enrollments, [Types::HmisSchema::SkippedEnrollment], null: true

    def resolve(project_id:)
      project = Hmis::Hud::Project.viewable_by(current_user).find_by(id: project_id)
      access_denied! unless project && policy_for(project, policy_type: :hmis_project).can_exit_closed_project_enrollments?

      unless Hmis::ClosedProjectEnrollmentsExiter.project_closed?(project)
        errors = HmisErrors::Errors.new
        errors.add :base, :invalid, full_message: 'Project must have an operating end date on or before today'
        return { errors: errors }
      end

      begin
        result = Hmis::ClosedProjectEnrollmentsExiter.call(project: project, acting_user: current_user)
      rescue Hmis::ClosedProjectEnrollmentsExiter::AlreadyRunningError => e
        errors = HmisErrors::Errors.new
        errors.add :base, :invalid, full_message: e.message
        return { errors: errors }
      end

      {
        project: project,
        exited_household_count: result.exited_household_ids.size,
        exited_enrollment_count: result.exited_enrollment_count,
        skipped_enrollments: result.skipped_enrollments,
      }
    end
  end
end
