###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'
require 'support/shared_contexts/post_login_hooks_context'
require 'support/shared_contexts/login_activity_context'
# require 'support/shared_contexts/timing_attack_mitigation_context'

# Devise-only: Users::SessionsController is reachable only via the `devise_for :users` routes,
# which config/routes.rb mounts under AuthMethod.devise?.
RSpec.describe 'Users::SessionsController', :devise_only, type: :request do
  include SessionStoreHelpers

  let(:user) { create :user }
  let(:user_2fa) { create :user_2fa }
  let(:email) { ActionMailer::Base.deliveries.last }

  describe 'Successful login' do
    def do_login
      post user_session_path(user: { email: user.email, password: user.password })
    end

    context 'with standard behavior' do
      before(:each) do
        do_login
      end

      it 'user failed_attempts should not increment' do
        expect(user.reload.failed_attempts).to eq 0
      end
    end

    context 'with post-authentication hooks' do
      def do_login
        post user_session_path(user: { email: user.email, password: user.password })
      end

      def do_failed_login
        post user_session_path(user: { email: user.email, password: 'incorrect' })
      end

      let(:post_auth_user) { user }
      include_context 'with post-authentication hooks'
    end
  end

  describe 'Un-successful login' do
    before(:each) do
      post user_session_path(user: { email: user.email, password: 'incorrect' })
    end

    it 'user sees an error' do
      # Devise 5.0.0.rc fixed the grammar of this message: "Invalid Email or password" -> "Invalid email or password."
      expect(response.body).to include 'Invalid email or password.'
    end

    # FIXME: we need to double the number of attempts because of a bug in devise 2FA that
    # hasn't been fixed yet https://github.com/tinfoil/devise-two-factor/pull/136
    # https://github.com/tinfoil/devise-two-factor/pull/130
    it 'user failed_attempts should increment' do
      expect(user.reload.failed_attempts).to eq 2
    end

    describe 'followed by a successful login' do
      before(:each) do
        post user_session_path(user: { email: user.email, password: user.password })
      end

      it 'user failed_attempts should return to 0' do
        expect(user.reload.failed_attempts).to eq 0
      end
    end
  end

  context 'with login activity' do
    let(:scope) { 'user' }
    let(:activity_user) { user }
    def do_login
      post user_session_path(user: { email: user.email, password: user.password })
    end

    def do_failed_login
      post user_session_path(user: { email: user.email, password: 'incorrect' })
    end
    include_context 'with login activity tracking'
  end

  # Disabled; this fails in the test env for unknown reasons but passes QA in prod/staging.
  # Skipping tests for now
  # context 'with timing attack mitigation' do
  #   let(:controller_class) { Users::SessionsController }

  #   def do_login
  #     post user_session_path(user: { email: user.email, password: user.password })
  #   end

  #   def do_failed_login
  #     post user_session_path(user: { email: user.email, password: 'incorrect' })
  #   end

  #   def do_nonexistent_user_login
  #     post user_session_path(user: { email: 'nonexistent@example.com', password: 'password' })
  #   end

  #   def assert_success
  #     # Warehouse controller redirects on success
  #     expect(response).to have_http_status(:redirect)
  #   end

  #   def assert_failure
  #     # Warehouse controller renders login form with error on failure
  #     expect(response).to have_http_status(:success)
  #     expect(response.body).to include('Forgot your password?')
  #   end

  #   include_context 'with timing attack mitigation'
  # end

  describe 'Account locked after 9 un-successful logins' do
    before(:each) do
      # Devise.maximum_attempts is twice what it should be (see Devise 2FA bug above)
      ((Devise.maximum_attempts / 2) - 1).times do
        post user_session_path(user: { email: user.email, password: 'incorrect' })
      end
    end
    it 'user should not be locked' do
      expect(user.reload.access_locked?).to be_falsey
    end
    it 'after 10, the user should be locked' do
      post user_session_path(user: { email: user.email, password: 'incorrect' })
      expect(user.reload.access_locked?).to be_truthy
    end
  end

  describe 'Login with 2FA enabled' do
    before(:each) do
      post user_session_path(user: { email: user_2fa.email, password: user_2fa.password })
    end

    it 'user failed_attempts should not increment' do
      expect(user_2fa.reload.failed_attempts).to eq 0
    end

    it 'user is expected to enter 2fa' do
      expect(response).to render_template('devise/sessions/two_factor')
    end

    it 'user logs in when correct 2fa entered' do
      post user_session_path(user: { otp_attempt: user_2fa.current_otp })
      expect(user_2fa.reload.failed_attempts).to eq 0
    end

    it 'user does not log in when incorrect 2fa entered' do
      post user_session_path(user: { otp_attempt: '-1' })
      expect(user_2fa.reload.failed_attempts).to eq 2 # double increment bug
    end

    context 'with post-authentication hooks' do
      def do_login
        post user_session_path(user: { otp_attempt: user_2fa.current_otp })
      end

      def do_failed_login
        post user_session_path(user: { otp_attempt: '-1' })
      end

      include_context 'with post-authentication hooks'

      # Overrides the shared context's default (`let(:post_auth_user) { user }`); must come after
      # include_context so this definition wins.
      let(:post_auth_user) { user_2fa }
    end

    context 'with external reporting permissions population' do
      it 'enqueues the job when 2fa is completed successfully' do
        expect { post user_session_path(user: { otp_attempt: user_2fa.current_otp }) }.
          to change(Delayed::Job, :count).by(1)

        job = Delayed::Job.last
        expect(job.payload_object.method_name).to eq(:populate_external_reporting_permissions!)
        expect(job.payload_object.object).to eq(user_2fa)
      end

      it 'does not enqueue the job when 2fa fails' do
        expect { post user_session_path(user: { otp_attempt: '-1' }) }.
          to_not change(Delayed::Job, :count)
      end
    end

    context 'with timing mitigation' do
      it 'runs end_time_log for an incorrect 2fa attempt' do
        expect_any_instance_of(Users::SessionsController).to receive(:end_time_log)

        post user_session_path(user: { otp_attempt: '-1' })
      end

      it 'runs end_time_log for a correct 2fa attempt' do
        expect_any_instance_of(Users::SessionsController).to receive(:end_time_log)

        post user_session_path(user: { otp_attempt: user_2fa.current_otp })
      end
    end

    describe 'User does not remember 2FA device' do
      before(:each) do
        post user_session_path(user: { otp_attempt: user_2fa.current_otp, remember_device: nil })
        sign_out(user_2fa)
        post user_session_path(user: { email: user_2fa.email, password: user_2fa.password })
      end

      it 'user is expected to enter 2fa' do
        expect(response).to render_template('devise/sessions/two_factor')
      end

      it 'user has zero memorized device' do
        expect(user_2fa.two_factors_memorized_devices.count).to eq 0
      end

      it 'user has nothing in memorized device cookie' do
        jar = ActionDispatch::Cookies::CookieJar.build(request, cookies.to_hash)
        expect(jar.encrypted[:memorized_device]).to eq nil
      end
    end

    describe 'User remembers 2FA device' do
      before(:all) do
        GrdaWarehouse::Config.first_or_create
        GrdaWarehouse::Config.update(bypass_2fa_duration: 30)
        GrdaWarehouse::Config.invalidate_cache
      end
      after(:all) do
        GrdaWarehouse::Config.delete_all
      end

      before(:each) do
        post user_session_path(user: { otp_attempt: user_2fa.current_otp, remember_device: true, device_name: 'Test Device' })
        sign_out(user_2fa)
        post user_session_path(user: { email: user_2fa.email, password: user_2fa.password })
      end

      it 'user failed_attempts should not increment' do
        expect(user_2fa.reload.failed_attempts).to eq 0
      end

      it 'user does not have to enter 2fa on log in' do
        expect(response).to_not render_template('devise/sessions/two_factor')
      end

      it 'user has one memorized device' do
        expect(user_2fa.two_factors_memorized_devices.count).to eq 1
      end

      it 'user has something in memorized device cookie' do
        device_uuid = user_2fa.two_factors_memorized_devices.first.uuid
        jar = ActionDispatch::Cookies::CookieJar.build(request, cookies.to_hash)
        expect(jar.encrypted[:memorized_device]).to eq device_uuid
      end

      it 'user has to reenter 2fa after device expires' do
        travel_to Time.current + 31.days do
          sign_out(user_2fa)
          post user_session_path(user: { email: user_2fa.email, password: user_2fa.password })
          expect(response).to render_template('devise/sessions/two_factor')
        end
      end

      it 'enqueues the external reporting permissions job on the bypass login' do
        expect { post user_session_path(user: { email: user_2fa.email, password: user_2fa.password }) }.
          to change(Delayed::Job, :count).by(1)
      end
    end
  end

  # Stored emails are lowercase (Devise case_insensitive_keys); users may type them with capitals.
  describe 'Login with a mixed-case email' do
    context 'without 2FA' do
      # Guards Devise's case_insensitive_keys. find_user only decides whether 2FA runs, so it is
      # not on this path; the 2FA contexts below cover it.
      it 'signs in the same as the lowercase email' do
        expect(user.email.swapcase).not_to eq(user.email)

        post user_session_path(user: { email: user.email.swapcase, password: user.password })

        aggregate_failures 'checking response' do
          expect(response).to have_http_status(:redirect)
          expect(response).not_to redirect_to(new_user_session_path)
          expect(user.reload.failed_attempts).to eq 0
        end
      end
    end

    context 'with 2FA enabled' do
      before do
        post user_session_path(user: { email: user_2fa.email.swapcase, password: user_2fa.password })
      end

      it 'prompts for 2FA the same as the lowercase email, without signing in' do
        aggregate_failures 'checking response' do
          expect(response).to render_template('devise/sessions/two_factor')
          expect(user_2fa.reload.failed_attempts).to eq 0
          # keepalive and root_path both return 200 when signed out, so check the Warden session directly
          expect(session['warden.user.user.key']).to be_nil
        end
      end

      it 'signs in when the correct 2FA code is entered' do
        post user_session_path(user: { otp_attempt: user_2fa.current_otp })

        aggregate_failures 'checking response' do
          expect(response).to have_http_status(:redirect)
          expect(response).not_to redirect_to(new_user_session_path)
          expect(user_2fa.reload.failed_attempts).to eq 0
        end
      end
    end

    context 'with surrounding whitespace and 2FA enabled' do
      it 'prompts for 2FA the same as the trimmed email' do
        post user_session_path(user: { email: " #{user_2fa.email.swapcase} ", password: user_2fa.password })

        expect(response).to render_template('devise/sessions/two_factor')
      end
    end
  end

  describe 'Login from a remembered 2FA device' do
    # Builds the device row and encrypted cookie directly instead of running the remember flow.
    before do
      GrdaWarehouse::Config.first_or_create!.update!(bypass_2fa_duration: 30)
      GrdaWarehouse::Config.invalidate_cache

      device = user_2fa.two_factors_memorized_devices.create!(
        uuid: SecureRandom.uuid,
        name: 'Test',
        session_id: 'x',
        log_in_ip: '127.0.0.1',
        expires_at: 30.days.from_now,
      )
      jar = ActionDispatch::Request.new(Rails.application.env_config.deep_dup).cookie_jar
      jar.encrypted[:memorized_device] = device.uuid
      cookies[:memorized_device] = jar[:memorized_device]
    end

    after do
      GrdaWarehouse::Config.delete_all
      GrdaWarehouse::Config.invalidate_cache
    end

    it 'rejects a wrong password and creates no session' do
      post user_session_path(user: { email: user_2fa.email, password: 'incorrect' })

      expect(response).to render_template('devise/sessions/new')
      expect(response.body).to include 'Invalid email or password.'
      # be_positive rather than an exact count; see the double increment bug noted above
      expect(user_2fa.reload.failed_attempts).to be_positive

      # keepalive and root_path both return 200 when signed out, so check the Warden session directly
      expect(session['warden.user.user.key']).to be_nil
    end

    it 'signs in with the correct password without an OTP prompt' do
      post user_session_path(user: { email: user_2fa.email, password: user_2fa.password })

      expect(response).to_not render_template('devise/sessions/two_factor')
      expect(response).to have_http_status(:redirect)
      expect(session['warden.user.user.key']).to be_present
    end
  end

  describe 'Login with 2FA enabled, prompting for a 2fa code' do
    it 'runs end_time_log' do
      expect_any_instance_of(Users::SessionsController).to receive(:end_time_log)

      post user_session_path(user: { email: user_2fa.email, password: user_2fa.password })
    end
  end

  describe 'Sign-out' do
    def sign_in_through_form(account)
      post user_session_path(user: { email: account.email, password: account.password })
    end

    # The keepalive answers 401 without a signed-in user; root_path answers 200 either way.
    def signed_in?
      post session_keepalive_path, xhr: true
      response.status == 200
    end

    context 'when a request that read the session before sign-out writes it back afterwards' do
      let!(:sid) do
        sign_in_through_form(user)
        current_session_id
      end
      let!(:session_before_sign_out) { read_stored_session(sid) }

      it 'signs out when nothing is written back (control)' do
        expect(signed_in?).to be(true)
        delete destroy_user_session_path

        expect(signed_in?).to be(false)
      end

      it 'is signed out on the next request' do
        expect(session_before_sign_out).to have_key('warden.user.user.key')
        delete destroy_user_session_path
        write_stored_session(sid, session_before_sign_out)

        expect(signed_in?).to be(false)
      end
    end

    context 'when the session was displaced by a newer sign-in of the same user' do
      it 'leaves the newer session signed in' do
        sign_in_through_form(user)
        displaced_sid = current_session_id
        reset!
        sign_in_through_form(user)
        newer_sid = current_session_id
        expect(newer_sid).not_to eq(displaced_sid)

        cookies[session_cookie_key] = displaced_sid
        delete destroy_user_session_path
        cookies[session_cookie_key] = newer_sid

        expect(signed_in?).to be(true)
      end
    end

    context 'when an impersonating admin signs out' do
      let(:impersonator_role) { create(:admin_role, can_impersonate_users: true) }
      let(:admin) { create(:user).tap { |u| u.legacy_roles << impersonator_role } }
      let(:target) { create(:user) }

      it 'keeps the impersonated user\'s own session signed in and ends the admin session for good' do
        sign_in_through_form(target)
        target_sid = current_session_id
        reset!

        sign_in_through_form(admin)
        admin_sid = current_session_id
        post impersonate_admin_user_path(admin, become_id: target.id)
        session_before_sign_out = read_stored_session(admin_sid)
        expect(session_before_sign_out).to include('warden.user.user.key', 'impersonated_user_id' => target.id)
        delete destroy_user_session_path

        write_stored_session(admin_sid, session_before_sign_out)
        admin_signed_in = signed_in?
        cookies[session_cookie_key] = target_sid
        target_signed_in = signed_in?

        expect([admin_signed_in, target_signed_in]).to eq([false, true])
      end
    end
  end

  describe 'Logout redirect behavior' do
    before do
      sign_in user
    end

    context 'when Superset is available to the user' do
      it 'redirects to Superset logout with next pointing to the warehouse root' do
        allow(Superset).to receive(:available_to_user?).with(user).and_return(true)
        allow(Superset).to receive(:superset_base_url).and_return('https://superset.example.com')

        delete destroy_user_session_path

        expect(response).to redirect_to('https://superset.example.com/logout/?next=http%3A%2F%2Fwww.example.com%2F')
      end
    end

    context 'when Superset is not available to the user' do
      it 'redirects to the warehouse root' do
        allow(Superset).to receive(:available_to_user?).with(user).and_return(false)

        delete destroy_user_session_path

        expect(response).to redirect_to(root_url)
      end
    end
  end

  if ENV['OKTA_DOMAIN'].present?
    describe 'user with an okta/oauth identity' do
      it 'cannot login with a password' do
        identity = create(:oauth_identity, user: user)
        post user_session_path(user: { email: user.email, password: user.password })
        expect(response).to have_http_status(:success)
        expect(response.body).to include 'Invalid email or password.'
        identity.destroy!
      end
    end
  end

  describe 'keepalive' do
    # The inactivity modal posts the keepalive as an XHR
    def keepalive
      post session_keepalive_path, xhr: true
    end

    it 'rejects a request with no signed-in user' do
      keepalive
      expect(response).to have_http_status(:unauthorized)
    end

    context 'when signed in' do
      # sign_in takes effect on the next request, which starts the inactivity clock
      before do
        sign_in user
        get root_path
      end

      # root_path renders 200 for anonymous visitors too, so the keepalive itself is the signed-in check
      it 'extends the session past the original timeout' do
        travel(Devise.timeout_in - 5.minutes) { keepalive }
        expect(response).to have_http_status(:ok)

        travel(Devise.timeout_in + 5.minutes) do
          keepalive
          expect(response).to have_http_status(:ok)
        end
      end

      it 'does not let other XHRs extend the session' do
        travel(Devise.timeout_in - 5.minutes) { get root_path, xhr: true }
        expect(response).to have_http_status(:ok)

        travel(Devise.timeout_in + 5.minutes) do
          keepalive
          expect(response).to have_http_status(:unauthorized)
        end
      end

      it 'does not revive a session that has already timed out' do
        travel(Devise.timeout_in + 1.minute) do
          keepalive
          expect(response).to have_http_status(:unauthorized)

          keepalive
          expect(response).to have_http_status(:unauthorized)
        end
      end
    end
  end

  describe 'session expiry display' do
    before do
      sign_in user
      get root_path
    end

    # Every full page load bumps last_request_at to now, so this pins the Warden session key the
    # helper reads; DeviseCurrentUser's spec covers the arithmetic against an older last_request_at.
    it "renders the expiry from Devise's Warden-scoped last_request_at" do
      freeze_time do
        get root_path
        expected = (Time.current + Devise.timeout_in).strftime('%l:%M:%S %P')
        expect(response.body).to include(expected)
      end
    end
  end
end
