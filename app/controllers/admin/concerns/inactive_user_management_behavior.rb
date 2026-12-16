###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

module Admin
  module Concerns
    # Auth-agnostic inactive-user (reactivation) behavior, shared by Devise and JWT arms
    module InactiveUserManagementBehavior
      extend ActiveSupport::Concern

      included do
        include ViewableEntities # TODO: START_ACL remove when ACL transition complete
        include ::Admin::Concerns::AdminRoleGrantLock
        before_action :require_can_edit_users!
        around_action :with_admin_role_grant_lock, only: [:reactivate]
      end

      def index
        # Preload :legacy_roles — the index view renders the legacy-role names, not :roles.
        @users = user_scope.preload(:roles, :legacy_roles)
        @pagy, @users = pagy(@users)
      end

      def search
        search_query = GrdaWarehouse::ClientSearchQuery.find_by(id: params[:id])
        return handle_invalid_query('Search query not found') if search_query.nil?

        search_query.touch
        perform_search(search_query.query_params)
      end

      def reactivate
        @user = user_scope.find(params[:id].to_i)
        @user.transaction do
          # paper_trail.update_columns writes even when the record is invalid and still records a
          # PaperTrail version; plain update_columns would skip the version entirely.
          @user.paper_trail.update_columns(active: true, last_activity_at: Time.current, expired_at: nil)
          after_reactivate
        end
        redirect_to({ action: :index }, notice: "User #{@user.name} re-activated")
      end

      def title_for_index
        'User List'
      end

      # Specific follow-up per authentication arm (devise or IdP)
      private def after_reactivate
        raise NotImplementedError
      end

      private def user_scope
        User.inactive
      end

      private def perform_search(search_params = {})
        @query = search_params['q'].presence
        if @query
          @users = user_scope.text_search(@query, sort_by_best_match: true)
        else
          @users = user_scope.none
        end

        @pagy, @users = pagy(@users.preload(:roles, :legacy_roles))
        render :index
      end

      private def handle_invalid_query(message)
        flash[:error] = message
        redirect_to admin_inactive_users_path
      end
    end
  end
end
