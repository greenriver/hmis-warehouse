###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

module Admin
  module Concerns
    # Auth-agnostic bulk of the admin user-management surface
    module UserManagementBehavior
      extend ActiveSupport::Concern

      # Valid entity types for AJAX loading. Combines known AccessGroup entity types with coc_codes
      # which is handled separately as it's stored as a JSON array rather than associations.
      VALID_ENTITY_TYPES = (AccessGroup.known_entity_types.map(&:to_s) + ['coc_codes']).freeze

      included do
        include ViewableEntities # TODO: START_ACL remove when ACL transition complete
        include ::Admin::Concerns::AdminPasswordConfirmation
        include ::Admin::Concerns::AdminRoleGrantLock

        before_action :require_can_edit_users!, except: [:stop_impersonating]
        around_action :with_admin_role_grant_lock, only: [:confirm, :update]
        before_action :set_user, only: [:edit, :unlock, :confirm, :update, :destroy, :impersonate, :un_expire, :expire_password]
        before_action :require_can_impersonate_users!, only: [:impersonate]
        after_action :log_user, only: [:show, :edit, :update, :destroy, :unlock, :un_expire, :expire_password]
        helper_method :sort_column, :sort_direction
      end

      def index
        # TODO: START_ACL replace when ACL transition complete
        # preload(:access_controls, :oauth_identities).
        @users = user_scope.preload(:access_controls, :roles, :oauth_identities)
        # END_ACL

        @users = @users.order(sort_column => sort_direction) if manually_sorted?

        @pagy, @users = pagy(@users)
      end

      def edit
        initialize_two_factor_secret_for_edit
        @group = @user.access_group # TODO: START_ACL remove when ACL transition complete
        @user.build_system_contact if @user.system_contact.nil?
        @system_alerts = GrdaWarehouse::AlertDefinition.system_alerts.active.order(:name)

        # Preload all contacts with their entities and alert definitions for contact relationships display
        # Exclude contacts whose entities (projects/organizations) have been deleted
        @user_contacts = @user.contacts.not_system_contacts.
          active_subscriptions.
          with_active_entities.
          includes(:entity, :alert_definitions).
          order(type: :asc).
          to_a

        # Import CSV Monitor notifications (user_id is cross-DB)
        @import_csv_monitor_configs = GrdaWarehouse::NotificationConfiguration.
          where(user_id: @user.id, source_type: 'GrdaWarehouse::ImportCsvMonitor', active: true).
          includes(source: :data_source).
          to_a
      end

      def confirm
        return if adding_admin?

        @redirecting = true
        @system_alerts = GrdaWarehouse::AlertDefinition.system_alerts.active.order(:name)
        update
        # early return if the response body was set by update(), avoid double-render error
        return if performed?

        redirect_to({ action: :edit }, notice: 'User updated')
      end

      def impersonate
        become = User.find(params[:become_id].to_i)
        impersonate_user(become)
        redirect_after_impersonation_change
      end

      def stop_impersonating
        stop_impersonating_user
        # A copy of the session still impersonating, written back by a request that began earlier, is
        # signed out on its next request instead of resuming the impersonation.
        renew_session_token
        redirect_after_impersonation_change
      end

      # Superset keeps its own session, so end it when the warehouse identity changes. Only a
      # Doorkeeper grant in this session can have started one (see config/initializers/doorkeeper.rb).
      private def redirect_after_impersonation_change
        return redirect_to(root_path) unless session.delete(:superset_session_started)

        redirect_to(Superset.logout_url(root_url), allow_other_host: true)
      end

      def update
        if adding_admin? && !admin_password_confirmed?(confirmation_params[:confirmation_password])
          flash.now[:error] = 'User not updated. Incorrect password'
          render :confirm
          return
        end

        email_before = @user.email

        begin
          User.transaction do
            skip_email_reconfirmation
            # Associations don't play well with acts_as_paranoid, so manually clean up user ACLs
            @user.user_group_members.where.not(user_group_id: assigned_user_group_ids).destroy_all unless changing_to_acls?

            # TODO: START_ACL remove when ACL transition complete
            # Associations don't play well with acts_as_paranoid, so manually clean up user roles
            if ! user_using_or_changing_to_acls?
              @user.user_roles.where.not(role_id: user_params[:legacy_role_ids]&.select(&:present?)).destroy_all
              @user.access_groups.not_system.
                where.not(id: user_params[:access_group_ids]&.select(&:present?)).each do |g|
                  # Don't remove or add system groups
                  next if g.system?

                  g.remove(@user)
                end
            end
            # END_ACL
            disable_two_factor_if_requested

            # The User Group data is not captured for update when using the Role-Based view. This means it will not be included
            # in the params when switching from Role-Based permissions to ACLs. In order to prevent wiping out any existing
            # user_group_id data, we need to ignore this param when changing to an ACL based permissions.
            # The reverse is true for the access_group_ids field.
            params_to_update = user_params
            params_to_update = params_to_update.except(:user_group_ids) if changing_to_acls?
            params_to_update = params_to_update.except(:access_group_ids) if changing_to_role_based?
            @user.update!(params_to_update)

            # if we have a user to copy user groups from, add them
            copy_user_groups if user_using_or_changing_to_acls?
            # TODO: START_ACL remove when ACL transition complete
            @user.set_viewables viewable_params unless user_using_or_changing_to_acls?
            # END_ACL

            # possible external calls to IDP within a transaction. Acceptable compromise to ensure
            # active record validations run and keycloak and local records stay in sync
            after_profile_update
          end
        rescue ActiveRecord::ActiveRecordError
          flash.now[:error] = 'Please review the form problems below'
          render :edit
          return
        end

        # Queue recomputation of external report access
        @user.delay(queue: ENV.fetch('DJ_SHORT_QUEUE_NAME', :short_running)).populate_external_reporting_permissions!

        if HmisEnforcement.hmis_enabled?
          begin
            @user.sync_to_hud_users(previous_email: email_before)
          rescue StandardError => e
            Rails.logger.error("[HMIS] HUD user sync failed (user #{@user.id}): #{e.class}: #{e.message}")
            redirect_to edit_admin_user_path(@user), alert: 'User updated, but HMIS sync failed. Your changes were saved.'
            return
          end
        end

        respond_with(@user, location: edit_admin_user_path(@user)) unless @redirecting
      end

      def search
        search_query = GrdaWarehouse::ClientSearchQuery.find_by(id: params[:id])
        return handle_invalid_query('Search query not found') if search_query.nil?

        search_query.touch
        perform_search(search_query.query_params)
      end

      # Loads select options for entity type dropdowns in the user form via AJAX for lazy loading.
      # This endpoint provides HTML option elements for large entity collections to improve
      # initial page load performance by deferring data loading until needed.
      #
      # @param entity_type [String] The type of entity to load options for. Must be one of:
      #   'data_sources', 'organizations', 'projects', 'project_access_groups',
      #   'coc_codes', 'reports', 'project_groups', 'cohorts'
      # @param base [String] The base parameter name for form inputs, defaults to 'user'
      # @param id [String] Optional user ID when editing existing user to load current selections
      #
      # @return [String] Rendered partial containing HTML option/optgroup elements
      # @return [JSON] Error response with appropriate HTTP status code on failure
      #
      # @example Load project options for new user
      #   GET /admin/users/load_select_options?entity_type=projects&base=user
      # @example Load organization options for existing user
      #   GET /admin/users/load_select_options?entity_type=organizations&base=user&id=123
      #
      # @raise [JSON] 400 Bad Request for invalid/missing entity_type
      # @raise [JSON] 404 Not Found if user ID provided but user doesn't exist
      # @raise [JSON] 500 Internal Server Error for unexpected failures
      #
      # @note This endpoint is protected by require_can_edit_users! before_action
      # @note We explicitly do not have an id as part of the url, it is passed as a param to support new and existing users
      # @see ViewableEntities concern for entity building methods
      def load_select_options
        entity_type = validate_entity_type_param
        return if performed? # Early return if validation failed and response was already rendered

        base = validate_base_param
        @user = load_user_for_entity_options

        begin
          entity = build_entity_options(entity_type, base)
          render partial: 'users/select_options', locals: { entity: entity }
        rescue StandardError => e
          Rails.logger.error "Failed to load select options for #{entity_type}: #{e.message}"
          render json: { error: 'Failed to load options' }, status: :internal_server_error
        end
      end

      # --- Template hooks: Admin::UsersController (Devise) and Admin::Idp::UsersController (IdP) each
      # redefine every hook below, even where their arm's behavior is a no-op, so a missing override
      # raises here instead of silently doing nothing. See those controllers for what each arm does. ---

      private def initialize_two_factor_secret_for_edit
        raise NotImplementedError
      end

      private def disable_two_factor_if_requested
        raise NotImplementedError
      end

      private def after_deactivate
        raise NotImplementedError
      end

      private def after_profile_update
        raise NotImplementedError
      end

      private def skip_email_reconfirmation
        raise NotImplementedError
      end

      # Validates the entity_type parameter for load_select_options endpoint.
      # Ensures the requested entity type is supported and prevents potential security issues
      # from arbitrary entity type values.
      #
      # @return [String] The validated entity type if valid
      # @return [nil] Returns nil and renders JSON error response if invalid
      #
      # @note Renders 400 Bad Request response for invalid/missing entity types
      # @note Valid entity types are: data_sources, organizations, projects,
      #   project_access_groups, coc_codes, reports, project_groups, cohorts
      private def validate_entity_type_param
        entity_type = params[:entity_type]
        valid_entity_types = VALID_ENTITY_TYPES

        unless entity_type.present? && valid_entity_types.include?(entity_type)
          render json: { error: 'Invalid or missing entity type' }, status: :bad_request
          return nil
        end

        entity_type
      end

      # Validates and sanitizes the base parameter for form input naming.
      # The base parameter determines the prefix used for form field names
      # (e.g., 'user[projects][]' vs 'invitation[projects][]').
      #
      # @return [String] The sanitized base parameter, defaults to 'user'
      #
      # @note Always returns a safe string value, never nil
      # @note Strips whitespace and falls back to 'user' for empty values
      private def validate_base_param
        base = params[:base]
        return 'user' unless base.present?

        # Sanitize base parameter to prevent potential issues
        base.to_s.strip.presence || 'user'
      end

      # Loads the appropriate User object for entity option building.
      # For existing users, loads the user.
      # For new users, creates a temporary User object for form building.
      #
      # @return [User] The user object (existing or new) for entity option building
      # @return [nil] Returns nil and renders JSON error response if user not found
      #
      # @note For existing users (when params[:id] present), reloads associations
      # @note For new users, returns a new User instance (not persisted)
      # @note Renders 404 Not Found response if user ID provided but user doesn't exist
      private def load_user_for_entity_options
        return User.new if params[:id].blank?

        begin
          User.find(params[:id])
        rescue ActiveRecord::RecordNotFound
          render json: { error: 'User not found' }, status: :not_found
          return nil
        end
      end

      # Builds entity options hash for the specified entity type and base parameter.
      # Delegates to appropriate ViewableEntities concern methods to generate
      # form field configurations with collections, selected values, and metadata.
      #
      # @param entity_type [String] The validated entity type to build options for
      # @param base [String] The sanitized base parameter for form field naming
      #
      # @return [Hash] Entity options hash containing:
      #   - :collection - The available items for selection
      #   - :selected - Currently selected item IDs
      #   - :input_html - HTML attributes for form inputs
      #   - :as - Form field type (:select, :grouped_select, etc.)
      #   - Other metadata specific to the entity type
      #
      # @raise [ArgumentError] If entity_type is not supported (should not happen with validation)
      #
      # @note Relies on ViewableEntities concern methods for actual option building
      # @see ViewableEntities concern for individual entity building methods
      private def build_entity_options(entity_type, base)
        case entity_type
        when 'data_sources'
          data_source_viewability(base)
        when 'organizations'
          organization_viewability(base)
        when 'projects'
          project_viewability(base)
        when 'project_access_groups'
          project_access_group_viewability(base)
        when 'coc_codes'
          coc_viewability(base)
        when 'reports'
          user_reports_assignability(base)
        when 'project_groups'
          project_groups_editability(base)
        when 'cohorts'
          cohort_editability(base)
        else
          raise ArgumentError, "Unsupported entity type: #{entity_type}"
        end
      end

      private def copy_user_groups
        return unless @user
        return unless user_params[:copy_form_id].present?

        source_user = User.active.not_system.find(user_params[:copy_form_id].to_i)
        return unless source_user

        source_user.user_groups.each do |group|
          group.add(@user)
        end
      end

      def destroy
        @user.paper_trail_event = 'deactivate'
        # paper_trail.update_column() allows us to update the user even if the record is invalid, while
        # still recording a version (plain update_column bypasses PaperTrail's callbacks entirely)
        @user.transaction do
          @user.paper_trail.update_column(:active, false)
          after_deactivate
        end
        redirect_to({ action: :index }, notice: "User #{@user.name} deactivated")
      end

      def title_for_show
        @user.name
      end
      alias_method :title_for_edit, :title_for_show
      alias_method :title_for_destroy, :title_for_show
      alias_method :title_for_update, :title_for_show

      def title_for_index
        'User List'
      end

      private def changing_to_acls?
        params[:user][:permission_context] == 'acls' && @user.permission_context != params[:user][:permission_context]
      end

      private def changing_to_role_based?
        params[:user][:permission_context] == 'role_based' && @user.permission_context != params[:user][:permission_context]
      end

      private def user_using_or_changing_to_acls?
        @user.using_acls? || changing_to_acls?
      end

      # True when the save would store an administrative role the user doesn't hold, or put one into
      # effect that isn't in effect now. Computed from the submitted params before anything is written,
      # and memoized because the save changes the associations it reads.
      private def adding_admin?
        return @adding_admin if defined?(@adding_admin)

        @adding_admin = administrative_role_to_confirm.present?
      end

      private def administrative_role_to_confirm
        roles_now = @user.using_acls? ? @user.roles : @user.legacy_roles
        return if roles_now.map(&:has_super_admin_permissions?).any?

        in_effect_now = roles_now.pluck(:id)
        held = @user.roles.pluck(:id) | @user.legacy_roles.pluck(:id)

        # Roles granted through a group are listed first so the confirm page names them that way
        [
          [true, (group_role_ids(effective_user_group_ids) - in_effect_now) | (group_role_ids(stored_user_group_ids) - held)],
          # TODO: START_ACL remove when ACL transition complete
          [false, (effective_legacy_role_ids - in_effect_now) | (submitted_legacy_role_ids - held)],
          # END_ACL
        ].each do |via_group, role_ids|
          role = Role.where(id: role_ids).detect(&:administrative?)
          next unless role

          @admin_role_name = role.role_name
          @admin_role_via_group = via_group
          return role
        end
        nil
      end

      private def group_role_ids(user_group_ids)
        return [] if user_group_ids.blank?

        AccessControl.where(user_group_id: user_group_ids).joins(:role).distinct.pluck(Role.arel_table[:id])
      end

      # Groups whose roles are in effect once the save is done
      private def effective_user_group_ids
        return [] unless acls_after_save?

        # update ignores the submitted groups when switching to ACLs
        kept = changing_to_acls? ? @user.user_group_ids : assigned_user_group_ids
        kept | copy_source_user_group_ids
      end

      # Groups the save stores, whether or not they are in effect
      private def stored_user_group_ids
        changing_to_acls? ? [] : assigned_user_group_ids
      end

      # An inactive or missing source is left for update to refuse
      private def copy_source_user_group_ids
        return [] if check_params[:copy_form_id].blank?

        User.active.not_system.find_by(id: check_params[:copy_form_id].to_i)&.user_group_ids || []
      end

      # TODO: START_ACL remove when ACL transition complete
      # Only the exact value 'acls' selects ACLs; any other stored value is role-based
      private def acls_after_save?
        return @user.using_acls? unless check_params.key?(:permission_context)

        check_params[:permission_context] == 'acls'
      end

      private def effective_legacy_role_ids
        return [] if acls_after_save?
        return submitted_legacy_role_ids if check_params.key?(:legacy_role_ids)

        # update keeps the stored legacy roles when an ACL user switches and submits none
        @user.using_acls? ? @user.legacy_role_ids : []
      end

      private def submitted_legacy_role_ids
        check_params[:legacy_role_ids]&.select(&:present?)&.map(&:to_i) || []
      end
      # END_ACL

      # Memoized, so use it only before update writes anything; user_params adds the user's stored system groups
      private def check_params
        @check_params ||= user_params
      end

      private def assigned_user_group_ids
        user_params[:user_group_ids]&.reject(&:blank?)&.map(&:to_i) || []
      end

      private def user_scope
        User.active.not_system
      end

      private def user_params
        base_params = params[:user] || ActionController::Parameters.new
        base_params.permit(
          :last_name,
          :first_name,
          :email,
          :talent_lms_email,
          :phone,
          :agency_id,
          :exclude_from_directory,
          :exclude_phone_from_directory,
          :notify_on_new_account,
          :receive_file_upload_notifications,
          :notify_on_vispdat_completed,
          :notify_on_client_added,
          :notify_on_anomaly_identified,
          :receive_account_request_notifications,
          :otp_required_for_login,
          :expired_at,
          :training_completed,
          :copy_form_id,
          :permission_context,
          user_group_ids: [],
          superset_roles: [],
          # TODO: START_ACL remove when ACL transition complete
          legacy_role_ids: [],
          access_group_ids: [],
          coc_codes: [],
          # END_ACL
          contact_attributes: [:id, :first_name, :last_name, :phone, :email, :role],
          system_contact_attributes: [:id, alert_definition_ids: []],
        ).

          tap do |result|
            # TODO: START_ACL remove when ACL transition complete
            result[:coc_codes] ||= []
            # re-add system groups so we don't remove them here
            result[:access_group_ids] ||= []
            result[:access_group_ids] += @user.access_groups.system.pluck(:id).map(&:to_s)
            # END_ACL

            # User params will never include system user groups in user_group_ids, re-add any of those before saving
            result[:user_group_ids] ||= []
            result[:user_group_ids] += @user.user_groups.system.pluck(:id)
            result[:agency_id] = agency_scope.where(id: result[:agency_id]).pick(:id) if result.key?(:agency_id)
          end.
          except(*externally_managed_param_keys)
      end

      private def externally_managed_param_keys
        raise NotImplementedError
      end

      private def confirmation_params
        params.require(:user).permit(
          :confirmation_password,
        )
      end

      private def viewable_params
        params.require(:user).permit(
          data_sources: [],
          organizations: [],
          projects: [],
          project_access_groups: [],
          reports: [],
          cohorts: [],
          project_groups: [],
        )
      end

      private def manually_sorted?
        params[:sort].present?
      end

      private def sort_column
        params[:sort].presence_in(['email', 'first_name', 'last_name']) || 'last_name'
      end

      private def sort_direction
        params[:direction].presence_in(['asc', 'desc']) || 'asc'
      end

      private def set_user
        @user = User.find(params[:id].to_i)

        set_agencies
      end

      private def set_agencies
        @agencies = agency_scope.order(:name)
      end

      private def agency_scope
        Agency.all
      end

      private def perform_search(search_params = {})
        @query = search_params['q'].presence
        if @query
          @users = user_scope.text_search(@query, sort_by_best_match: !manually_sorted?)
        else
          @users = user_scope.none
        end

        @users = @users.order(sort_column => sort_direction) if manually_sorted?
        @pagy, @users = pagy(@users)
        render :index
      end

      private def handle_invalid_query(message)
        flash[:error] = message
        redirect_to admin_users_path
      end
    end
  end
end
