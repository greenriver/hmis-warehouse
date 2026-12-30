###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

# PaperTrail doesn't track join tables, so a project group's changes to `projects` are recorded here
# as a version of the group, with the project ids before and after under `member_project_ids`.
# Soft-deleting or restoring a project changes `projects` without a version, so one version's
# "after" ids can differ from the next one's "before" ids.
module ProjectMembershipHistory
  extend ActiveSupport::Concern

  def replace_projects!(new_projects)
    transaction do
      ids_before = projects.pluck(:id).sort
      self.projects = new_projects
      ids_after = projects.pluck(:id).sort
      record_membership_change(ids_before, ids_after) if ids_before != ids_after
    end
  end

  private def record_membership_change(ids_before, ids_after)
    return unless PaperTrail.enabled? && PaperTrail.request.enabled? && PaperTrail.request.enabled_for_model?(self.class)

    versions.create!(
      event: 'update',
      whodunnit: PaperTrail.request.whodunnit,
      object_changes: { member_project_ids: [ids_before, ids_after] },
      **PaperTrail.request.controller_info.to_h,
    )
  end
end
