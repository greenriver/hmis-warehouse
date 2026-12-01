###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

class ProjectsController < ApplicationControllerV2
  include ArelHelper

  before_action :set_project, only: [:show, :update, :edit, :destroy]
  authorize_with { project_policy.can_view? }
  authorize_with(only: :destroy) { project_policy.can_destroy? }
  authorize_with(only: [:edit, :update]) { project_policy.can_edit? }
  before_action :set_census_params, only: [:show]

  helper_method def project_policy
    current_user.policy_for(@project)
  end

  def show
    @clients = @project.service_history_enrollments.entry.
      joins(:enrollment).
      preload(:client).
      order(she_t[:first_date_in_program].desc, she_t[:last_date_in_program].desc)
    @pagy, @clients = pagy(@clients)
    current_user.policy_context.preload_client_dependencies(@clients.map(&:client_id))
  end

  def edit
  end

  def update
    @project.update(project_params)
    @project.enable_enrollment_aggregation! if @project.saved_change_to_combine_enrollments? && @project.combine_enrollments?
    respond_with @project, location: project_path(@project, coc_code: params[:coc_code])
  end

  def destroy
    name = @project.ProjectName
    DeleteItemJob.perform_later(item_id: @project.id, item_class: @project.class.name)
    flash[:notice] = "Project: #{name} was successfully queued for removal.  Please check back in a few minutes."
    respond_with @project, location: data_source_path(@project.data_source, coc_code: params[:coc_code])
  end

  private def project_params
    permitted = [
      :confidential,
      :active_homeless_status_override,
      :include_in_days_homeless_override,
      :extrapolate_contacts,
    ]
    permitted << :combine_enrollments if @project.can_set_combine_enrollments?(current_user)
    params.require(:project).permit(*permitted)
  end

  private def set_census_params
    @show_census = GrdaWarehouse::WarehouseReports::ReportDefinition.
      where(url: 'censuses').
      viewable_by(current_user).exists?
    # The census filter drops projects the user can't report on, so hide the
    # chart rather than render it empty
    @show_census &&= GrdaWarehouse::Hud::Project.
      viewable_by(current_user, permission: :can_view_assigned_reports).
      where(id: @project.id).
      exists?

    return unless @show_census

    @census_filter_params = {
      project_ids: [@project.id],
      start: Date.current - 3.years,
      end: Date.current - 1.day,
      aggregation_level: :by_project,
      aggregation_type: :inventory,
    }
  end

  private def project_scope
    project_source.viewable_by(current_user, confidential_scope_limiter: :all, permission: :can_view_projects)
  end

  private def project_source
    GrdaWarehouse::Hud::Project
  end

  private def set_project
    @project = project_scope.
      includes(:organization, :geographies, :inventories, :funders).
      find(params[:id].to_i)
  end

  # whitelist filter-able columns
  private def filter_columns
    params.require(:project).
      permit(ProjectType: [], OrganizationID: [], data_source_id: [])
  end

  def sort_column
    project_source.column_names.include?(params[:sort]) ? params[:sort] : 'ProjectName'
  end

  def sort_direction
    ['asc', 'desc'].include?(params[:direction]) ? params[:direction] : 'asc'
  end

  def flash_interpolation_options
    { resource_name: 'Project' }
  end
end
