###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

class Users::InvitationsController < Devise::InvitationsController
  include Admin::Concerns::AdminPasswordConfirmation
  include Admin::Concerns::AdminRoleGrantLock
  prepend_before_action :require_can_edit_users!, only: [:new, :create, :confirm]
  around_action :with_admin_role_grant_lock, only: [:confirm, :create]
  include ViewableEntities # TODO: START_ACL remove when ACL transition complete

  # GET /resource/invitation/new
  def new
    @agencies = Agency.order(:name)
    @system_alerts = GrdaWarehouse::AlertDefinition.system_alerts.active.order(:name)
    user_options = {}
    user_options[:permission_context] = 'acls' if User.anyone_using_acls?
    @user = User.new(user_options)
  end

  def confirm
    @user = User.new
    create unless creating_admin?
  end

  # POST /resource/invitation
  def create
    # if the account will be an admin, check that the signed-in admin has confirmed this action with their password
    if creating_admin? && !admin_password_confirmed?(confirmation_params[:confirmation_password])
      flash.now[:error] = 'User not updated. Incorrect password'
      @user = User.new
      render :confirm
      return
    end

    # create the new user account and send an invitation. Note that we are sending an email within a tx here which
    # isn't ideal. This assumes a robust and responsive delivery service such as aws ses
    @user = nil
    User.transaction do
      @user = invite_and_find_or_create_user
      raise ActiveRecord::Rollback if @user.errors.any?
    end

    # handle errors from devise
    if @user.errors.empty?
      set_flash_message :notice, :send_instructions, email: @user.email if is_flashing_format? && @user.invitation_sent_at
      redirect_to edit_admin_user_path(@user)
    else
      @agencies = Agency.order(:name)
      @system_alerts = GrdaWarehouse::AlertDefinition.system_alerts.active.order(:name)
      render :new
    end
  end

  private def invite_and_find_or_create_user
    # if only a deleted account matches the email, restore it so devise's invitable will find it
    account = existing_account
    account.restore if account&.deleted?

    # will find or create a user record
    user = User.invite!(invite_params.except(:legacy_role_ids), current_user) do |u|
      # If the user creating the account explicitly indicated they didn't need to send an invitation
      # skip sending the invitation.  This is used when bulk creating accounts ahead of when
      # someone should be given access to the application.
      u.skip_invitation = invite_params[:skip_invitation]&.to_i == 1
    end
    return user if user.errors.present?

    # Roles need to be added as a second pass since devise invitable doesn't know how to handle them
    user.update!(invite_params)
    user.set_viewables(viewable_params.to_h.symbolize_keys) # TODO: START_ACL remove when ACL transition complete
    # if we have a user to copy user groups from, add them
    copy_user_groups(user: user) if user.using_acls?

    return user
  end

  # The account the invitation will use. Normalizes the email as Devise does, and prefers a live account.
  private def existing_account
    email = invite_params[:email].to_s.strip.downcase
    User.find_by(email: email) || User.only_deleted.where(email: email).order(:id).last
  end

  # An administrative role already stored on the account that the invitation would put into effect
  private def stored_admin_role_to_confirm
    account = existing_account
    return unless account

    # TODO: START_ACL replace when ACL transition complete
    # Keep only the user group branch. The deleted-account check below stays.
    acls = invite_params.key?(:permission_context) ? invite_params[:permission_context] == 'acls' : account.using_acls?
    # A submitted list replaces the stored one and is checked separately
    return if invite_params.key?(acls ? :user_group_ids : :legacy_role_ids)

    stored = acls ? account.roles : account.legacy_roles
    in_effect_now = account.using_acls? ? account.roles : account.legacy_roles
    # END_ACL
    in_effect_now_ids = account.deleted? ? [] : in_effect_now.pluck(:id)
    Role.where(id: stored.pluck(:id) - in_effect_now_ids).detect(&:administrative?)
  end

  private def copy_user_groups(user:)
    return unless user

    source_user = copy_source_user
    return unless source_user

    source_user.user_groups.each do |group|
      group.add(user)
    end
  end

  # GET /resource/invitation/accept?invitation_token=abcdef
  def edit
    super
  end

  # PUT /resource/invitation
  def update
    super
  end

  # GET /resource/invitation/remove?invitation_token=abcdef
  def destroy
    super
  end

  private

  def invite_params
    params.require(:user).permit(
      :last_name,
      :first_name,
      :email,
      :phone,
      :agency_id,
      :receive_file_upload_notifications,
      :receive_account_request_notifications,
      :notify_on_vispdat_completed,
      :notify_on_client_added,
      :notify_on_anomaly_identified,
      :expired_at,
      :copy_form_id,
      :exclude_from_directory,
      :exclude_phone_from_directory,
      :notify_on_new_account,
      :otp_required_for_login,
      :training_completed,
      :skip_invitation,
      :permission_context,
      user_group_ids: [],
      superset_roles: [],
      # TODO: START_ACL remove when ACL transition complete
      legacy_role_ids: [],
      access_group_ids: [],
      coc_codes: [],
      # END_ACL
      contact_attributes: [:id, :first_name, :last_name, :phone, :email, :role],
    )
  end

  # TODO: START_ACL remove when ACL transition complete
  def viewable_params
    params.require(:user).permit(
      data_sources: [],
      organizations: [],
      projects: [],
      reports: [],
      cohorts: [],
      project_groups: [],
      project_access_groups: [],
    )
  end
  # END_ACL

  def confirmation_params
    params.require(:user).permit(
      :confirmation_password,
    )
  end

  # User groups the new account will join, either assigned directly or copied from another user
  private def assigned_user_group_ids
    direct_ids = invite_params[:user_group_ids]&.reject(&:blank?)&.map(&:to_i) || []
    copied_ids = copy_source_user&.user_groups&.pluck(:id) || []
    (direct_ids + copied_ids).uniq
  end

  private def copy_source_user
    return unless invite_params[:copy_form_id].present?

    User.active.not_system.find(invite_params[:copy_form_id].to_i)
  end

  private def creating_admin?
    @creating_admin ||= begin
      adming_admin = false
      # If we're assigning some user groups (with ACLs and associated roles)
      if assigned_user_group_ids.present?
        assigned_roles = AccessControl.where(user_group_id: assigned_user_group_ids).joins(:role).distinct.pluck(Role.arel_table[:id])
        Role.where(id: assigned_roles).find_each do |role|
          # If any role we're adding is administrative, make note, and present the confirmation page
          if role.administrative?
            @admin_role_name = role.role_name
            adming_admin = true
            break
          end
        end
      end
      # TODO: START_ACL remove when ACL transition complete
      role_ids = invite_params[:legacy_role_ids]&.select(&:present?)&.map(&:to_i) || []
      role_ids.each do |id|
        role = Role.find(id)
        if role.administrative?
          @admin_role_name = role.name.humanize
          adming_admin = true
        end
      end
      # END_ACL
      if !adming_admin && (role = stored_admin_role_to_confirm)
        @admin_role_name = role.role_name
        adming_admin = true
      end
      adming_admin
    end
  end
end
