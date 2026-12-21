###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

module HmisAdmin
  class ProjectGroupsController < ApplicationController
    include EnforceHmisEnabled

    before_action :require_hmis_admin_access! # for now, only HMIS admins can view/edit these
    before_action :set_project_group, only: [:edit, :update, :destroy, :show]

    def index
      @project_groups = Hmis::ProjectGroup.all.preload(:data_source, :projects)
      @project_groups = @project_groups.text_search(params[:q]) if params[:q].present?
      @ce_eligibility_project_group_id = begin
        Hmis::Ce.configuration.eligibility_project_group_id
      rescue Hmis::Ce::Configuration::Misconfiguration
        nil
      end
    end

    def new
      @project_group = project_group_source.new
    end

    # When creating a new Project Group, user must specify name and data source. Criteria is set on update only.
    def create
      @project_group = project_group_source.new(
        name: create_project_group_params[:name],
        data_source_id: create_project_group_params[:data_source_id],
        inclusion_criteria: {}.to_json, # empty to start
      )
      raise 'must be hmis data source' unless @project_group.data_source.hmis?

      project_group_source.transaction do
        @project_group.save!
        redirect_to hmis_admin_project_group_path(@project_group), notice: 'Project Group was successfully created.'
      rescue Exception => e
        flash.now[:error] = @project_group.errors.full_messages.join(', ') if @project_group.errors.any?
        flash.now[:error] ||= e.message
        render action: :new
      end
    end

    def edit
    end

    def show
    end

    def update
      p = edit_project_group_params

      @project_group.name = p[:name]
      @project_group.notes = p[:notes]
      @project_group.slug = p[:slug] if p.key?(:slug)
      @project_group.inclusion_criteria = Hmis::ProjectGroupCriteria.new(p[:inclusion_criteria].to_h, data_source_id: @project_group.data_source_id).to_json
      @project_group.exclusion_criteria = Hmis::ProjectGroupCriteria.new(p[:exclusion_criteria].to_h, data_source_id: @project_group.data_source_id).to_json

      project_group_source.transaction do
        @project_group.save!
        @project_group.maintain_projects!
        redirect_to hmis_admin_project_group_path(@project_group), notice: 'Project Group was successfully updated.'
      rescue Exception => e
        flash.now[:error] = @project_group.errors.full_messages.join(', ') if @project_group.errors.any?
        flash.now[:error] ||= e.message
        render action: :edit
      end
    end

    def destroy
      destroyed = false
      project_group_source.transaction do
        @project_group.remove_from_group_viewable_entities!
        destroyed = @project_group.destroy
        raise ActiveRecord::Rollback unless destroyed
      end

      if destroyed
        redirect_to hmis_admin_project_groups_path, notice: 'Project Group was successfully deleted.'
      else
        redirect_to hmis_admin_project_group_path(@project_group), flash: { error: @project_group.errors.full_messages.join(', ') }
      end
    end

    private

    def project_group_source
      Hmis::ProjectGroup
    end

    def project_group_scope
      project_group_source.
        editable_by(current_user).
        includes(:projects).order(name: :asc)
    end

    def set_project_group
      @project_group = Hmis::ProjectGroup.viewable_by(current_user).find(params[:id])
    end

    def create_project_group_params
      params.require(:filters).permit(
        :name,
        :data_source_id,
      )
    end

    def edit_project_group_params
      inclusion_criteria_params = [
        :all_projects_in_data_source,
        {
          project_ids: [],
          organization_ids: [],
          project_type_numbers: [],
          coc_codes: [],
        },
      ]
      exclusion_criteria_params = inclusion_criteria_params + [:closed_projects]

      params.require(:filters).permit(
        :name,
        :notes,
        :slug,
        inclusion_criteria: inclusion_criteria_params,
        exclusion_criteria: exclusion_criteria_params,
      )
    end
  end
end
