###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

# Display only; the run narrows enrollments with apply_criteria. Each source below limits
# the projects, so the list is their intersection rather than the union FilterBase shows.
class MaYyaReport::Filter < ::Filters::FilterBase
  attr_writer :viewer

  # The user the description is shown to; confidential names are masked for them, not the runner.
  def viewer
    @viewer || user
  end

  # The runner may have been soft-deleted since the run.
  def user
    @user ||= User.with_deleted.find(user_id)
  end

  def included_project_scope
    scope = all_project_scope
    scope = scope.where(id: selected_project_ids) if project_selection_applies?
    scope = scope.joins(:organization).merge(organizations_in_scope) if organizations_apply?
    scope = scope.where(data_source_id: data_sources_in_scope.select(:id)) if data_sources_apply?
    scope = scope.where(id: projects_in_cocs.select(:id)) if coc_codes.present?
    scope
  end

  def chosen_projects
    return ['Unavailable (the user who ran this report has been deleted)'] if user.deleted? && any_project_source_chosen?
    return nil unless project_selection_applies? || organizations_apply? || data_sources_apply? || coc_codes.present?

    projects = included_project_scope.preload(:organization).to_a
    viewer.policy_context.preload_project_dependencies(projects.map(&:id)) if projects.any?
    names = projects.map { |project| project.name(viewer) }.sort
    names.presence || ['None (no project matches every filter)']
  end

  private def any_project_source_chosen?
    project_ids.present? || project_group_ids.present? || organization_ids.present? || data_source_ids.present? || coc_codes.present?
  end

  private def project_selection_applies?
    project_group_ids.present? || selected_project_ids.present?
  end

  private def selected_project_ids
    ids = []
    ids += project_ids if user.report_filter_visible?(:project_ids)
    GrdaWarehouse::ProjectGroup.where(id: project_group_ids).each do |group|
      ids += group.projects.pluck(:id)
    end
    ids.uniq
  end

  private def organizations_apply?
    organization_ids.present? && user.report_filter_visible?(:organization_ids)
  end

  private def organizations_in_scope
    GrdaWarehouse::Hud::Organization.
      viewable_by(user, permission: :can_view_assigned_reports).
      where(id: organization_ids)
  end

  private def data_sources_apply?
    data_source_ids.present? && user.report_filter_visible?(:data_source_ids)
  end

  private def data_sources_in_scope
    GrdaWarehouse::DataSource.viewable_by(user).where(id: data_source_ids)
  end

  private def projects_in_cocs
    GrdaWarehouse::Hud::Project.where(id: all_coc_code_scope.in_coc(coc_code: coc_codes).select(p_t[:id]))
  end
end
