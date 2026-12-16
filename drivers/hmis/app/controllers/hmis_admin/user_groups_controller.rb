###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

class HmisAdmin::UserGroupsController < ApplicationController
  include EnforceHmisEnabled

  before_action :require_hmis_admin_access!
  before_action :set_user_group, only: [:edit, :update, :destroy]

  def index
    @sort = params[:sort].presence_in(UserGroupSorting::SORT_OPTIONS.keys) || UserGroupSorting::DEFAULT_SORT
    @user_groups = user_group_scope.sort_by_option(@sort)
    @user_groups = @user_groups.text_search(params[:q]) if params[:q].present?
    @pagy, @user_groups = pagy(@user_groups)
  end

  def new
    @user_group = user_group_scope.new
  end

  def create
    @user_group = user_group_scope.new
    @user_group.assign_attributes(user_group_params.except(:user_ids))
    Hmis::UserGroup.transaction do
      @user_group.add(offered_users(submitted_user_ids)) if @user_group.save
    end

    respond_with(@user_group, location: hmis_admin_user_groups_path)
  end

  def edit
  end

  def update
    user_ids = submitted_user_ids
    users_to_add = []
    users_to_remove = []
    unless user_ids.nil?
      users_to_add = offered_users(user_ids - @user_group.user_ids)
      users_to_remove = @user_group.users.where.not(id: user_ids).to_a
    end

    Hmis::UserGroup.transaction do
      @user_group.add(users_to_add) # add with papertrail
      @user_group.remove(users_to_remove) # destroy with paranoia
      # Saving the name last clears the permission cache, even when the name is unchanged
      @user_group.update!(user_group_params.except(:user_ids))
    end
    User.clear_cached_permissions

    redirect_to({ action: :index }, notice: "User Group #{@user_group.name} updated.")
  end

  def destroy
    if @user_group.users.exists?
      redirect_to({ action: :index }, alert: 'Remove all users before deleting this group')
      return
    end

    @user_group.destroy
    redirect_to({ action: :index }, notice: "User Group #{@user_group.name} removed.")
  end

  private def user_group_scope
    Hmis::UserGroup
  end

  private def user_group_params
    params.require(:user_group).permit(
      :name,
      user_ids: [],
    )
  end

  private def user_options
    Hmis::User.where(id: User.active.not_system.select(:id)).
      or(Hmis::User.where(id: @user_group.user_ids)).
      order(:last_name, :first_name)
  end
  helper_method :user_options

  private def offered_users(user_ids)
    user_options.where(id: user_ids)
  end

  private def submitted_user_ids
    return nil unless params[:user_group]&.key?(:user_ids)

    user_group_params[:user_ids]&.reject(&:blank?)&.map(&:to_i)
  end

  private def set_user_group
    @user_group = user_group_scope.find(params[:id].to_i)
  end
end
