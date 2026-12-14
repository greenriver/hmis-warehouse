###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

class Users::SessionsController < Devise::SessionsController
  include AuthenticatesWithTwoFactor
  prepend_before_action(
    :authenticate_with_two_factor,
    if: -> { action_name == 'create' && two_factor_enabled? },
  )
  # Wraps the entire :create callback chain (including authenticate_with_two_factor and Devise's
  # own filters), so the timing log always runs.
  prepend_around_action :time_login, only: :create
  # The keepalive is an XHR, which skip_timeout would otherwise exclude from extending the session.
  skip_before_action :skip_timeout, only: :keepalive

  # Minimum required login processing time for ALL login attempts (seconds)
  MIN_REQ_LOGIN_TIME = 2

  def time_login
    begin_time_log
    yield
  ensure
    end_time_log
  end

  def begin_time_log
    # Timestamp for tracking login time to help ensure that the application response time is consistent for valid/invalid usernames.
    # This helps prevent using login method time to enumerate valid vs invalid usernames
    @session_create_timestamp = Time.current
  end

  def end_time_log
    # Wait a semi-random length of time to return after a login attempt to prevent using login time analysis to enumerate valid usernames.
    # We want to make sure valid and invalid username attempts all take the same minimum amount of time to process and then add a random salt.
    elapsed = Time.current - @session_create_timestamp
    wait_time = MIN_REQ_LOGIN_TIME - elapsed + rand(0.5..1)
    sleep(wait_time) if wait_time.positive? && elapsed < MIN_REQ_LOGIN_TIME
  end

  def create
    super do |resource|
      post_sign_in!(resource)
    end
  end

  # Devise::SessionsController#create never runs for a 2FA login, since require_no_authentication
  # (a Devise before_action) redirects as soon as authenticate_with_two_factor signs the user in.
  # This method overrides the no-op for warehouse users to ensure the post-sign-in logic runs.
  def after_two_factor_sign_in(user)
    post_sign_in!(user)
  end

  private def post_sign_in!(resource)
    # User has successfully signed in, so clear any unused reset token
    resource.update(reset_password_token: nil, reset_password_sent_at: nil) if resource.reset_password_token.present?
    # Note access for external reporting for OP Analytics
    resource.delay(queue: ENV.fetch('DJ_SHORT_QUEUE_NAME', :short_running)).populate_external_reporting_permissions!
  end

  def destroy
    request.env['last_user'] = true_user
    # Devise resets the session before after_sign_out_path_for runs.
    request.env['superset_session_started'] = session[:superset_session_started]
    # Devise's sign-out of all scopes ends the HMIS scope in this session too.
    rotate_session_token(:user)
    rotate_session_token(:hmis_user)

    super
  end

  # A session still holding the old token is signed out by session_limitable on its next request, even
  # if a write that began before sign-out restores it. Only the current session rotates, so signing out a
  # session that a newer sign-in displaced leaves the newer one intact. The warden user is the signed-in
  # user, not the one being impersonated. The conditional update makes the check and the rotation one
  # statement. Both models map to the users table, so the column is named per scope, not via alias_attribute.
  SESSION_TOKEN_COLUMNS = { user: :unique_session_id, hmis_user: :hmis_unique_session_id }.freeze

  private def rotate_session_token(scope)
    user = warden.user(scope: scope, run_callbacks: false)
    return unless user

    column = SESSION_TOKEN_COLUMNS.fetch(scope)
    user.class.where(:id => user.id, column => warden.session(scope)['unique_session_id']).
      update_all(column => Devise.friendly_token)
  end

  # Reading the current user is what extends the session: Devise's timeoutable hook bumps
  # last_request_at when Warden fetches the user (or signs them out if they've already timed out).
  def keepalive
    head(user_signed_in? ? :ok : :unauthorized)
  end

  def find_user
    if session[:otp_user_id]
      User.find(session[:otp_user_id])
    elsif user_params[:email]
      User.find_for_authentication(email: user_params[:email])
    end
  end

  def user_params
    params.require(:user).permit(:email, :password, :otp_attempt, :remember_device, :device_name)
  end

  def two_factor_enabled?
    find_user&.two_factor_enabled?
  end

  def training_complete?
    find_user&.training_complete?
  end

  def valid_otp_attempt?(user)
    user.validate_and_consume_otp!(clean_code)
  end

  def valid_backup_code_attempt?(user)
    user.invalidate_otp_backup_code!(clean_code)
  end

  private def clean_code
    user_params[:otp_attempt].gsub(/[^0-9a-z]/, '')
  end

  # override devise to add 'allow_other_host: true' so we can redirect to okta or superset
  def respond_to_on_destroy(non_navigational_status: :no_content)
    respond_to do |format|
      format.all { head non_navigational_status }
      format.any(*navigational_formats) do
        redirect_to(
          after_sign_out_path_for(resource_name),
          status: Devise.responder.redirect_status,
          allow_other_host: true,
        )
      end
    end
  end
end
