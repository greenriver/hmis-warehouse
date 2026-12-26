###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

module Admin
  class UserGroupsController < ApplicationController
    before_action -> { add_kb_page_topics('warehouse-access-controls') }

    before_action :require_can_edit_users!
    before_action :set_group, only: [:edit, :update, :destroy]

    def index
      @sort = params[:sort].presence_in(UserGroupSorting::SORT_OPTIONS.keys) || UserGroupSorting::DEFAULT_SORT
      @groups = user_group_scope.without_source_entity.sort_by_option(@sort)
      @groups = @groups.text_search(params[:q]) if params[:q].present?
      @pagy, @groups = pagy(@groups)
    end

    def new
      @group = user_group_scope.new
    end

    def create
      @group = user_group_scope.new
      @group.update(group_params)
      @group.save
      respond_with(@group, location: edit_admin_user_group_path(@group))
    end

    def edit
    end

    def update
      users = User.where(id: group_params[:user_ids])
      users_to_remove = @group.users - users
      @group.add(users) # add with paper trail
      @group.remove(users_to_remove) # destroy with paranoia

      @group.update!(group_params.except(:user_ids)) # update name

      respond_with(@group, location: edit_admin_user_group_path(@group))
    end

    def destroy
      @group.destroy
      respond_with(@group, location: admin_user_groups_path)
    end

    private def user_group_scope
      UserGroup.not_system
    end

    private def group_params
      params.require(:user_group).permit(
        :name,
        user_ids: [],
      )
    end

    private def set_group
      @group = UserGroup.find(params[:id].to_i)
    end
  end
end
