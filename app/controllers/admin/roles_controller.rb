###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

module Admin
  class RolesController < ApplicationController
    before_action -> { add_kb_page_topics('warehouse-access-controls') }

    before_action :require_can_edit_roles!
    before_action :set_role, only: [:edit, :update, :destroy]

    require 'active_support'
    require 'active_support/core_ext/string/inflections'

    def index
      @roles = role_scope.order(name: :asc)
      @per_page_js = ['role_manager']
    end

    def new
      @role = Role.new
    end

    def edit
      @users = User.joins(:legacy_roles).merge(Role.where(id: @role.id)) # TODO: START_ACL remove when ACL transition complete
    end

    def update
      @role.update role_params
      respond_to do |format|
        format.html do
          respond_with(@role, location: admin_roles_path)
        end
        format.json do
          render(json: nil, status: :ok) if @role.errors.none?
          return
        end
      end
    end

    def batch_update
      begin
        Role.transaction do
          batch_params.fetch(:role, {}).each do |role_id, permissions|
            role_scope.find(role_id).update!(**permissions)
          end
        end
        flash[:notice] = 'All permissions saved'
      rescue ActiveRecord::RecordNotFound
        flash[:error] = 'Error saving permissions'
      end
      redirect_to(admin_roles_path)
    end

    def create
      @role = Role.create(role_params)
      respond_with(@role, location: admin_roles_path)
    end

    def destroy
      @role.destroy
      redirect_to({ action: :index }, notice: 'Role deleted')
    end

    def title_for_show
      @role.name
    end
    alias_method :title_for_edit, :title_for_show
    alias_method :title_for_destroy, :title_for_show
    alias_method :title_for_update, :title_for_show

    def title_for_index
      'Role List'
    end

    private

    def set_role
      @role = role_scope.find(params[:id].to_i)
    end

    def role_scope
      Role.editable
    end

    def batch_params
      params.permit(role: [*Role.permissions])
    end

    def role_params
      params.require(:role).
        permit(
          :name,
          Role.permissions,
        )
    end
  end
end
