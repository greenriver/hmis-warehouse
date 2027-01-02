###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

module Admin
  class UserGroupsController < ApplicationController
    include Admin::Concerns::AdminPasswordConfirmation
    include Admin::Concerns::AdminRoleGrantLock

    before_action -> { add_kb_page_topics('warehouse-access-controls') }

    before_action :require_can_edit_users!
    around_action :with_admin_role_grant_lock, only: [:update, :destroy]
    before_action :set_group, only: [:edit, :update, :destroy]

    def index
      @sort = params[:sort].presence_in(UserGroupSorting::SORT_OPTIONS.keys) || UserGroupSorting::DEFAULT_SORT
      @groups = user_group_scope.sort_by_option(@sort)
      @groups = @groups.text_search(params[:q]) if params[:q].present?
      @pagy, @groups = pagy(@groups)
    end

    def new
      @group = user_group_scope.new
    end

    def create
      @group = user_group_scope.new
      @group.assign_attributes(group_params.except(:user_ids))
      UserGroup.transaction do
        @group.add(offered_users(submitted_user_ids)) if @group.save
      end
      respond_with(@group, location: edit_admin_user_group_path(@group))
    end

    def edit
    end

    def update
      user_ids = submitted_user_ids
      users_to_add = []
      users_to_remove = []
      unless user_ids.nil?
        users_to_add = offered_users(user_ids - @group.user_ids).to_a
        users_to_remove = @group.users.where.not(id: user_ids).to_a
      end

      if users_to_add.any? && admin_role_name && !admin_password_confirmed?(params.dig(:user_group, :confirmation_password))
        @selected_user_ids = user_ids
        @group.assign_attributes(group_params.except(:user_ids))
        flash.now[:error] = 'User group not updated. Incorrect password'
        render :edit, status: :unprocessable_content
        return
      end

      UserGroup.transaction do
        @group.add(users_to_add)
        @group.remove(users_to_remove)
        @group.update!(group_params.except(:user_ids))
      end
      # After the commit, so a request running during the save can't cache the old access again
      User.clear_cached_permissions

      respond_with(@group, location: edit_admin_user_group_path(@group))
    end

    def destroy
      if @group.users.exists?
        flash[:alert] = 'Remove all users before deleting this group'
        redirect_to admin_user_groups_path
        return
      end

      @group.destroy
      respond_with(@group, location: admin_user_groups_path)
    end

    private def user_group_scope
      UserGroup.manually_managed
    end

    private def user_options
      User.where(id: User.active.not_system.select(:id)).
        or(User.where(id: @group.user_ids)).
        order(:last_name, :first_name)
    end
    helper_method :user_options

    private def admin_role_name
      @group.access_controls.includes(:role).filter_map(&:role).find(&:administrative?)&.role_name
    end
    helper_method :admin_role_name

    private def offered_users(user_ids)
      user_options.where(id: user_ids)
    end

    private def submitted_user_ids
      return nil unless params[:user_group]&.key?(:user_ids)

      group_params[:user_ids]&.reject(&:blank?)&.map(&:to_i)
    end

    private def group_params
      params.require(:user_group).permit(
        :name,
        user_ids: [],
      )
    end

    private def set_group
      @group = user_group_scope.find(params[:id].to_i)
    end
  end
end
