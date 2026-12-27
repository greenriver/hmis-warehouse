###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

class ProjectGroupsController < ApplicationController
  before_action :require_can_edit_some_project_groups!
  before_action :require_can_import_project_groups!, only: [:maintenance, :import]
  before_action :set_project_group, only: [:edit, :update, :destroy]
  before_action :set_access, only: [:edit, :update]
  before_action :set_hidden_picks_dropped_on_save, only: [:edit, :update]
  before_action :set_coc_codes_dropped_on_save, only: [:edit, :update]

  def index
    @project_groups = project_group_scope
    @project_groups = @project_groups.text_search(params[:q]) if params[:q].present?
    @pagy, @project_groups = pagy(@project_groups)
  end

  # Runs before `update` assigns the new options, so the page shown after a failed save still warns
  private def set_hidden_picks_dropped_on_save
    saved = @project_group.filter
    kept = @project_group.filter
    limit_selections_to_offered(kept)

    @hidden_picks_dropped_on_save = {
      project_ids: GrdaWarehouse::Hud::Project,
      organization_ids: GrdaWarehouse::Hud::Organization,
      data_source_ids: GrdaWarehouse::DataSource,
    }.any? do |key, model|
      dropped_ids = clean_ids(saved.public_send(key)) - kept.public_send(key)
      # Saved options can still list deleted records, which aren't hidden from the editor
      model.where(id: dropped_ids).exists?
    end
  end

  private def hidden_project_ids
    @hidden_project_ids ||= begin
      project_ids = @project_group.projects.pluck(:id)
      project_ids - viewable_ids(GrdaWarehouse::Hud::Project.viewable_by(current_user), project_ids)
    end
  end
  helper_method :hidden_project_ids

  # Narrower than `CocCode.viewable_by`, which also returns codes assigned to the user's
  # collections, whether or not the user can view a project in them
  private def offered_coc_codes
    @offered_coc_codes ||= begin
      viewable_projects = GrdaWarehouse::Hud::Project.viewable_by(current_user, permission: :can_view_projects)
      codes = GrdaWarehouse::Hud::ProjectCoc.joins(:project).merge(viewable_projects).distinct.pluck(:CoCCode)
      GrdaWarehouse::Lookups::CocCode.active.where(coc_code: codes).order(:coc_code).to_a
    end
  end
  helper_method :offered_coc_codes

  # Runs before `update` assigns the new options, so the page shown after a failed save still
  # names the codes
  private def set_coc_codes_dropped_on_save
    @coc_codes_dropped_on_save = @project_group.included_coc_codes - offered_coc_codes.map(&:coc_code)
  end

  private def excluded_coc_codes_kept_on_save
    @project_group.excluded_coc_codes - offered_coc_codes.map(&:coc_code)
  end
  helper_method :excluded_coc_codes_kept_on_save

  private def excluded_project_ids_kept_on_save
    saved_ids = clean_ids(@project_group.filter.excluded_project_ids)
    saved_ids - viewable_ids(offered_projects, saved_ids)
  end

  # Saved options can still list deleted projects, which have no effect on the group
  private def excluded_projects_kept_on_save_count
    GrdaWarehouse::Hud::Project.where(id: excluded_project_ids_kept_on_save).count
  end
  helper_method :excluded_projects_kept_on_save_count

  def new
    @project_group = project_group_source.new
    set_group_access
  end

  def create
    begin
      @project_group = project_group_source.new
      project_group_source.transaction do
        @project_group.assign_attributes(name: group_params[:name], notes: group_params[:notes])
        filter = ::Filters::ProjectGroupFilter.new(user_id: current_user.id, project_type_numbers: []).update(filter_params.merge(coc_codes: []))
        filter.coc_codes = []
        limit_selections_to_offered(filter)
        @project_group.options = filter.to_h
        @project_group.save!
        @project_group.maintain_projects!
        # If the user can't edit all project groups, make sure we add the user so they can access it later
        @project_group.replace_access(submitted_editors | [current_user], scope: :editor)
        Collection.maintain_system_groups(group: :project_groups)

        # TODO: START_ACL remove when ACL transition complete
        users = user_params[:users]&.reject(&:empty?)&.map(&:to_i)
        users << current_user.access_group.id
        @project_group.update_access(users)
        AccessGroup.maintain_system_groups(group: :project_groups)
        # END_ACL
      end
    rescue ActiveRecord::RecordInvalid => e
      flash.now[:error] = e.message
      set_group_access
      select_submitted_access
      render action: :new
      return
    end

    respond_with(@project_group, location: edit_project_group_path(@project_group.id))
  end

  def edit
    @reports = @project_group.data_quality_reports.order(started_at: :desc)
  end

  def update
    begin
      # The group is a warehouse record, access is saved in the app database too; both must roll back together
      project_group_source.transaction do
        ApplicationRecord.transaction do
          @project_group.assign_attributes(name: group_params[:name], notes: group_params[:notes])
          filter = ::Filters::ProjectGroupFilter.new(user_id: current_user.id, project_type_numbers: []).update(filter_params)
          filter.coc_codes = []
          limit_selections_to_offered(filter)
          @project_group.options = filter.to_h
          @project_group.save!
          @project_group.maintain_projects!
          apply_submitted_access
        end
      end
    rescue ActiveRecord::RecordInvalid => e
      flash.now[:error] = e.message
      select_submitted_access
      render action: :edit
      return
    end
    User.clear_cached_permissions
    respond_with(@project_group, location: location_after_update)
  end

  # A list whose key is absent is left alone. An empty list removes everything except All Project Groups.
  private def apply_submitted_access
    # START_ACL remove when ACL transition complete
    if user_params.key?(:users)
      # The form offers All Project Groups, which must always contain every group
      all_project_groups = AccessGroup.system_group(:project_groups)
      @project_group.update_access(clean_ids(user_params[:users]) | [all_project_groups.id])
    end
    # END_ACL
    return unless user_params.key?(:editor_ids)

    @project_group.replace_access(submitted_editors, scope: :editor)
  end

  private def submitted_editors
    User.active.not_system.where(id: clean_ids(user_params[:editor_ids])).to_a
  end

  # Permissions memoized on current_user predate any access change made by this request
  private def location_after_update
    user = User.find(current_user.id)
    if project_group_source.editable_by(user).exists?(@project_group.id)
      edit_project_group_path(@project_group)
    elsif user.can_edit_some_project_groups?
      project_groups_path
    else
      user.my_root_path
    end
  end

  def destroy
    unless @project_group.available_for_delete?
      flash[:error] = "#{@project_group.name} cannot be deleted, it is used to populate a cohort, or in determining CAS availability."
      redirect_to edit_project_group_path(@project_group)
      return
    end

    destroyed = nil
    project_group_source.transaction do
      @project_group.remove_from_group_viewable_entities!
      destroyed = @project_group.destroy
    end
    # Collection/AccessControl/UserGroup live in the primary database, so this
    # teardown is NOT covered by the warehouse transaction above — run it only
    # after the warehouse delete has committed.
    @project_group.remove_system_collections! if destroyed
    AccessGroup.maintain_system_groups
    respond_with(@project_group, location: project_groups_path)
  end

  def delete_multiple
    group_ids = params[:selections]&.try(:[], :group)&.reject(&:empty?)&.map(&:to_i)
    redirect_to project_groups_path and return unless group_ids

    destroyed_groups = []
    skipped_groups = []
    project_group_source.transaction do
      group_ids.each do |group|
        project_group = editable_project_group_scope.find(group)
        unless project_group.available_for_delete?
          skipped_groups << project_group
          next
        end

        project_group.remove_from_group_viewable_entities!
        destroyed = project_group.destroy
        destroyed_groups << project_group if destroyed
      end
    end
    # primary-database teardown, outside the warehouse transaction
    destroyed_groups.each(&:remove_system_collections!)
    AccessGroup.maintain_system_groups
    if skipped_groups.any?
      skipped_names = skipped_groups.map(&:name).to_sentence
      flash[:error] = "Some project groups were not deleted because they are used to populate a cohort, or in determining CAS availability: #{skipped_names}"
    end
    redirect_to project_groups_path
  end

  def maintenance
  end

  def download
    @project_groups = project_group_scope
    @project_groups = @project_groups.text_search(params[:q]) if params[:q].present?

    headers['Content-Disposition'] = "attachment; filename=Project Groups - #{Date.current.strftime('%Y-%m-%d')}.xlsx"
  end

  def import
    file = maintenance_params[:file]
    errors = project_group_source.import_csv(file)
    if errors.any?
      @errors = errors
      render action: :maintenance
    else
      flash[:notice] = 'Project groups imported'
      redirect_to action: :index
    end
  end

  private def maintenance_params
    params.require(:import).permit(:file)
  end

  # Saved options are resolved against every project (`Filters::SystemProjectHudFilter`), so a
  # save keeps only what the form's pickers offer this editor:
  # - Projects, organizations, and data sources: only ones offered to the editor. The edit page
  #   warns that saving drops the rest.
  # - Excluded projects: the editor's offered picks, plus the group's saved exclusions the editor
  #   isn't offered, since dropping an exclusion would add its project back. The form counts those.
  # - Included CoC codes: only ones offered to the editor. The edit page names the ones a save drops.
  # - Excluded CoC codes: kept like excluded projects, including saved ones the editor isn't offered,
  #   which the edit page lists.
  # - Project groups: cleared. The form has no project group picker.
  # Project types aren't limited. A project type or an included CoC covers every matching
  # non-confidential project.
  private def limit_selections_to_offered(filter)
    filter.project_ids = viewable_ids(offered_projects, filter.project_ids)
    filter.excluded_project_ids = viewable_ids(offered_projects, filter.excluded_project_ids) | excluded_project_ids_kept_on_save
    filter.organization_ids = clean_ids(filter.organization_ids) & offered_organization_ids
    filter.data_source_ids = clean_ids(filter.data_source_ids) & offered_data_source_ids
    filter.project_group_ids = []

    offered_codes = offered_coc_codes.map(&:coc_code)
    filter.included_coc_codes = filter.included_coc_codes & offered_codes
    filter.excluded_coc_codes = (filter.excluded_coc_codes & offered_codes) | excluded_coc_codes_kept_on_save
  end

  # Must match the projects `Api::ProjectsController` returns to the form's project pickers
  private def offered_projects
    scope = GrdaWarehouse::Hud::Project.viewable_by(current_user, permission: :can_view_projects)
    scope = scope.non_confidential unless current_user.can_view_confidential_project_names?
    scope.joins(:data_source, :organization).with_project_type(HudHelper.util.project_types.keys)
  end

  private def offered_organization_ids
    @offered_organization_ids ||= @project_group.filter.
      organization_options_for_select(user: current_user, permission: :can_view_projects).
      values.flatten(1).map(&:last)
  end

  private def offered_data_source_ids
    @offered_data_source_ids ||= @project_group.filter.
      data_source_options_for_select(user: current_user, permission: :can_view_projects).
      map(&:last)
  end

  private def viewable_ids(viewable_scope, submitted_ids)
    submitted_ids = clean_ids(submitted_ids)
    return [] if submitted_ids.empty?

    viewable_scope.where(id: submitted_ids).pluck(:id)
  end

  private def clean_ids(ids)
    Array.wrap(ids).reject(&:blank?).map(&:to_i)
  end

  def filter_params
    params.require(:filters).permit(::Filters::ProjectGroupFilter.new(user_id: current_user.id).known_params)
  end

  def group_params
    params.require(:filters).
      permit(
        :name,
        :notes,
      )
  end

  def user_params
    params.require(:filters).
      permit(
        users: [],
        editor_ids: [],
      )
  end

  def set_project_group
    @project_group = editable_project_group_scope.find(params[:id].to_i)
  end

  def set_access
    @editor_ids = @project_group.editable_access_control.user_ids
    set_group_access
  end

  def set_group_access
    # TODO: START_ACL remove when ACL transition complete
    @groups = @project_group.access_groups
    @group_ids = @project_group.access_group_ids
    # END_ACL
  end

  private def select_submitted_access
    @group_ids = clean_ids(user_params[:users]) if user_params.key?(:users)
    @editor_ids = clean_ids(user_params[:editor_ids]) if user_params.key?(:editor_ids)
  end

  def project_group_source
    GrdaWarehouse::ProjectGroup
  end

  def editable_project_group_scope
    project_group_source.editable_by(current_user)
  end

  def project_group_scope
    editable_project_group_scope.
      includes(:projects).order(name: :asc)
  end

  def flash_interpolation_options
    { resource_name: 'Project Group' }
  end
end
