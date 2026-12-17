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

  def included_project_scope
    scope = all_project_scope
    scope = scope.where(id: selected_project_ids) if project_selection_applies?
    scope = scope.joins(:organization).merge(organizations_in_scope) if organizations_apply?
    scope = scope.where(data_source_id: data_sources_in_scope.select(:id)) if data_sources_apply?
    scope = scope.where(id: projects_in_cocs.select(:id)) if coc_codes.present?
    scope
  end

  # The number of entries FilterBase#describe_filter_as_html names before "N more".
  DESCRIPTION_LIMIT = 5

  def describe_filter_as_html(keys = nil, limited: true, inline: false, labels: {})
    @project_name_limit = DESCRIPTION_LIMIT if limited
    super
  ensure
    @project_name_limit = nil
  end

  def chosen_projects
    return nil unless project_selection_applies? || organizations_apply? || data_sources_apply? || coc_codes.present?

    projects = included_project_scope.
      order(confidential_last, p_t[:ProjectName].asc, p_t[:id].asc).
      limit(@project_name_limit).
      preload(:organization).
      to_a
    return ['None (no project matches every filter)'] if projects.empty?

    viewer.policy_context.preload_project_dependencies(projects.map(&:id))
    names = projects.map { |project| project.name(viewer) }
    return names unless @project_name_limit && projects.size == @project_name_limit

    remaining = included_project_scope.count - @project_name_limit
    return names unless remaining.positive?

    # A string, so FilterBase#describe_filter_as_html doesn't shorten the list again.
    (names + ["#{remaining} more"]).to_sentence
  end

  # Confidential projects sort after the rest, so a masked name's position doesn't reveal
  # where its real name falls in the order.
  private def confidential_last
    in_confidential_org = GrdaWarehouse::Hud::Organization.confidential.
      where(o_t[:OrganizationID].eq(p_t[:OrganizationID]).and(o_t[:data_source_id].eq(p_t[:data_source_id]))).
      arel.exists
    Arel::Nodes::Ascending.new(p_t[:confidential].eq(true).or(in_confidential_org))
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
