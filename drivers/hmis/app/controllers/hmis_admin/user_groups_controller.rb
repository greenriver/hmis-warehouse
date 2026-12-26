###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

class HmisAdmin::UserGroupsController < ApplicationController
  include EnforceHmisEnabled

  before_action :require_hmis_admin_access!
  before_action -> { add_kb_page_topics('hmis-access-controls') }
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
    @user_group.update(user_group_params)

    respond_with(@user_group, location: hmis_admin_user_groups_path)
  end

  def edit
  end

  def update
    users = Hmis::User.where(id: user_group_params[:user_ids])
    users_to_remove = @user_group.users - users
    @user_group.add(users) # add with papertrail
    @user_group.remove(users_to_remove) # destroy with paranoia

    @user_group.update!(user_group_params.except(:user_ids)) # update name

    redirect_to({ action: :index }, notice: "User Group #{@user_group.name} updated.")
  end

  def destroy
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

  private def user_params
    params.require(:user_group).permit(
      :name,
    )
  end

  private def set_user_group
    @user_group = user_group_scope.find(params[:id].to_i)
  end
end
