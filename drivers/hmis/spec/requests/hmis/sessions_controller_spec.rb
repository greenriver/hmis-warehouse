###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'
require_relative 'login_and_permissions'
require_relative '../../support/hmis_base_setup'
require 'support/shared_contexts/post_login_hooks_context'
require 'support/shared_contexts/login_activity_context'
require 'support/shared_contexts/timing_attack_mitigation_context'

# Devise-only: drivers/hmis/config/routes.rb mounts Hmis::SessionsController under
# AuthMethod.devise?; the jwt arm serves hmis/logout from Hmis::Idp::SessionsController instead.
RSpec.describe 'Hmis::SessionsController', :devise_only, type: :request do
  include SessionStoreHelpers

  let(:user) { create :user }
  let(:hmis_user) { user.as_hmis_user.tap(&:reload) }
  let(:user_2fa) { create :user_2fa }
  let(:email) { ActionMailer::Base.deliveries.last }
  let!(:ds1) { create :hmis_primary_data_source }

  before(:all) do
    cleanup_test_environment
  end
  after(:all) do
    cleanup_test_environment
  end
  describe 'Successful login' do
    def do_login
      hmis_login(user)
    end

    context 'with standard behavior' do
      before(:each) do
        do_login
      end

      it 'user failed_attempts should not increment' do
        expect(user.reload.failed_attempts).to eq 0
      end

      it 'updates session id' do
        expect(user.reload.hmis_unique_session_id).to be_present
      end

      it 'allows API access' do
        expect(api_query_response.status).to eq 200
      end

      it 'logs out' do
        delete destroy_hmis_user_session_path
        expect(response.status).to eq 204
        expect(api_query_response.status).to eq 401
      end

      it 'sets CSRF cookie on successful login' do
        expect(cookies['CSRF-Token']).to be_present
      end
    end

    context 'with post-authentication hooks' do
      def do_login
        hmis_login(user)
      end

      def do_failed_login
        post hmis_user_session_path(hmis_user: { email: user.email, password: 'incorrect' }), headers: { 'HOST' => GraphqlHelpers::HMIS_HOSTNAME }
      end

      let(:post_auth_user) { hmis_user }
      include_context 'with post-authentication hooks'
    end
  end

  describe 'Sign-out' do
    let(:headers) { { 'HOST' => GraphqlHelpers::HMIS_HOSTNAME } }

    # The payload has no id when nobody is signed in.
    def user_payload
      get hmis_user_path(format: :json), headers: headers
      JSON.parse(response.body)
    end

    def signed_in_user_id
      user_payload['id']
    end

    context 'when a request that read the session before sign-out writes it back afterwards' do
      let!(:sid) do
        hmis_login(user)
        current_session_id
      end
      let!(:session_before_sign_out) { read_stored_session(sid) }

      it 'signs out when nothing is written back (control)' do
        expect(signed_in_user_id).to eq(user.id.to_s)
        hmis_logout
        expect(signed_in_user_id).to be_nil
      end

      it 'is signed out on the next request' do
        expect(session_before_sign_out).to have_key('warden.user.hmis_user.key')
        hmis_logout
        write_stored_session(sid, session_before_sign_out)

        expect(signed_in_user_id).to be_nil
      end

      it 'is rejected by the API on the next request' do
        expect(session_before_sign_out).to have_key('warden.user.hmis_user.key')
        hmis_logout
        write_stored_session(sid, session_before_sign_out)

        expect(api_query_response.status).to eq 401
      end
    end

    context 'when a request fails CSRF verification and a write that began earlier restores the session' do
      # Process-wide setting, off in the test environment; on only for the request under test.
      def with_forgery_protection
        original = ActionController::Base.allow_forgery_protection
        ActionController::Base.allow_forgery_protection = true
        yield
      ensure
        ActionController::Base.allow_forgery_protection = original
      end

      def send_with_bad_csrf_token
        with_forgery_protection do
          send(*request_args, headers: headers.merge('X-CSRF-Token' => 'not-the-session-token'))
        end
      end

      shared_examples 'a CSRF failure that ends the session for good' do
        it 'is signed out after the pre-failure session is written back' do
          hmis_login(user)
          sid = current_session_id
          session_before_failure = read_stored_session(sid)
          expect(session_before_failure).to have_key('warden.user.hmis_user.key')

          send_with_bad_csrf_token
          aggregate_failures do
            expect(response).to have_http_status(:unauthorized)
            expect(JSON.parse(response.body).dig('error', 'type')).to eq('unverified_request')
          end
          write_stored_session(sid, session_before_failure)

          expect(signed_in_user_id).to be_nil
        end

        it 'leaves a session displaced by a newer sign-in alone' do
          hmis_login(user)
          displaced_sid = current_session_id
          reset!
          hmis_login(user)
          newer_sid = current_session_id

          cookies[session_cookie_key] = displaced_sid
          send_with_bad_csrf_token
          aggregate_failures do
            expect(response).to have_http_status(:unauthorized)
            expect(JSON.parse(response.body).dig('error', 'type')).to eq('unverified_request')
          end
          cookies[session_cookie_key] = newer_sid

          expect(signed_in_user_id).to eq(user.id.to_s)
        end
      end

      context 'with the sign-out endpoint' do
        let(:request_args) { [:delete, destroy_hmis_user_session_path] }

        it_behaves_like 'a CSRF failure that ends the session for good'
      end

      context 'with an Hmis::BaseController endpoint' do
        let(:request_args) { [:post, hmis_impersonations_path] }

        it_behaves_like 'a CSRF failure that ends the session for good'
      end
    end

    context 'when the warehouse signs out on its own host' do
      # One cookie jar per host, as a browser keeps them; the example's own session shares a single jar.
      let(:hmis_browser) { open_session { |s| s.host! GraphqlHelpers::HMIS_HOSTNAME } }
      let(:warehouse_browser) { open_session { |s| s.host! 'warehouse.example.com' } }

      it 'leaves the HMIS session on the HMIS host signed in' do
        hmis_browser.post hmis_user_session_path(hmis_user: { email: user.email, password: user.password })
        warehouse_browser.post user_session_path(user: { email: user.email, password: user.password })

        warehouse_browser.post session_keepalive_path, xhr: true
        expect(warehouse_browser.response).to have_http_status(:ok)

        warehouse_browser.delete destroy_user_session_path
        warehouse_browser.post session_keepalive_path, xhr: true
        warehouse_unauthorized = warehouse_browser.response.status
        hmis_browser.get hmis_user_path(format: :json)

        aggregate_failures do
          expect(warehouse_unauthorized).to eq(401)
          expect(JSON.parse(hmis_browser.response.body)['id']).to eq(user.id.to_s)
        end
      end
    end

    context 'when the session was displaced by a newer sign-in of the same user' do
      it 'leaves the newer session signed in' do
        hmis_login(user)
        displaced_sid = current_session_id
        reset!
        hmis_login(user)
        newer_sid = current_session_id
        expect(newer_sid).not_to eq(displaced_sid)

        cookies[session_cookie_key] = displaced_sid
        hmis_logout
        cookies[session_cookie_key] = newer_sid

        expect(signed_in_user_id).to eq(user.id.to_s)
      end
    end

    context 'when the warehouse and HMIS share a host' do
      def sign_in_warehouse
        post user_session_path(user: { email: user.email, password: user.password }), headers: headers
      end

      # The warehouse keepalive answers 401 without a signed-in warehouse user.
      def warehouse_signed_in?
        post session_keepalive_path, xhr: true, headers: headers
        response.status == 200
      end

      def sign_in_both_scopes
        hmis_login(user)
        sign_in_warehouse
      end

      context 'when a request that read the session before a warehouse sign-out writes it back afterwards' do
        let!(:sid) do
          sign_in_both_scopes
          current_session_id
        end
        let!(:session_before_sign_out) { read_stored_session(sid) }

        it 'signs out the HMIS session when nothing is written back (control)' do
          expect(signed_in_user_id).to eq(user.id.to_s)
          delete destroy_user_session_path, headers: headers

          expect(signed_in_user_id).to be_nil
        end

        it 'keeps the HMIS session signed out' do
          expect(session_before_sign_out).to have_key('warden.user.hmis_user.key')
          delete destroy_user_session_path, headers: headers
          write_stored_session(sid, session_before_sign_out)

          expect(signed_in_user_id).to be_nil
        end
      end

      it 'leaves the newer HMIS session signed in when a displaced session signs out through the warehouse' do
        sign_in_both_scopes
        displaced_sid = current_session_id
        reset!
        sign_in_both_scopes
        newer_sid = current_session_id
        expect(newer_sid).not_to eq(displaced_sid)

        cookies[session_cookie_key] = displaced_sid
        delete destroy_user_session_path, headers: headers
        cookies[session_cookie_key] = newer_sid

        expect(signed_in_user_id).to eq(user.id.to_s)
      end

      it 'leaves the warehouse session signed in after an HMIS sign-out' do
        sign_in_both_scopes
        expect(warehouse_signed_in?).to be(true)

        hmis_logout(headers: headers)

        aggregate_failures do
          expect(signed_in_user_id).to be_nil
          expect(warehouse_signed_in?).to be(true)
        end
      end
    end

    context 'when an impersonating admin signs out' do
      let(:user_group) { create(:hmis_user_group) }
      let(:admin) do
        create(:hmis_user, data_source: ds1).tap do |u|
          create_access_control(u, ds1, with_permission: [:can_impersonate_users], user_group: user_group)
        end
      end
      let(:target) { create(:hmis_user, data_source: ds1).tap { |u| user_group.add(u) } }
      let(:next_user) { create(:hmis_user, data_source: ds1) }

      it 'does not leave the next user on the same browser impersonating' do
        hmis_login(admin)
        post hmis_impersonations_path, params: { user_id: target.id }, headers: headers
        expect(signed_in_user_id).to eq(target.id.to_s)
        hmis_logout
        expect(read_stored_session(current_session_id)).not_to have_key('impersonated_hmis_user_id')

        hmis_login(next_user)

        payload = user_payload
        aggregate_failures do
          expect(payload['id']).to eq(next_user.id.to_s)
          expect(payload['impersonating']).to be(false)
        end
      end

      it 'keeps the impersonated user\'s own session signed in and ends the admin session for good' do
        hmis_login(target)
        target_sid = current_session_id
        reset!

        hmis_login(admin)
        admin_sid = current_session_id
        post hmis_impersonations_path, params: { user_id: target.id }, headers: headers
        session_before_sign_out = read_stored_session(admin_sid)
        expect(session_before_sign_out).to include('warden.user.hmis_user.key', 'impersonated_hmis_user_id' => target.id)
        hmis_logout

        write_stored_session(admin_sid, session_before_sign_out)
        admin_session_user_id = signed_in_user_id
        cookies[session_cookie_key] = target_sid
        target_session_user_id = signed_in_user_id

        expect([admin_session_user_id, target_session_user_id]).to eq([nil, target.id.to_s])
      end

      it 'does not leave the next user impersonating when the session left the signed-in state without a sign-out' do
        hmis_login(admin)
        post hmis_impersonations_path, params: { user_id: target.id }, headers: headers
        stored = read_stored_session(current_session_id)
        expect(stored).to have_key('impersonated_hmis_user_id')
        write_stored_session(current_session_id, stored.except('warden.user.hmis_user.key', 'warden.user.hmis_user.session'))

        hmis_login(next_user)

        payload = user_payload
        aggregate_failures do
          expect(payload['id']).to eq(next_user.id.to_s)
          expect(payload['impersonating']).to be(false)
        end
      end
    end
  end

  describe 'Un-successful login' do
    before(:each) do
      post hmis_user_session_path(hmis_user: { email: user.email, password: 'incorrect' }), headers: { 'HOST' => GraphqlHelpers::HMIS_HOSTNAME }
    end

    it 'denies API access' do
      expect(api_query_response.status).to eq 401
    end

    # FIXME: we need to double the number of attempts because of a bug in devise 2FA that
    # hasn't been fixed yet https://github.com/tinfoil/devise-two-factor/pull/136
    # https://github.com/tinfoil/devise-two-factor/pull/130
    it 'user failed_attempts should increment' do
      expect(user.reload.failed_attempts).to eq 2
    end

    describe 'followed by a successful login' do
      before(:each) do
        hmis_login(user)
      end

      it 'user failed_attempts should return to 0' do
        expect(user.reload.failed_attempts).to eq 0
      end
    end
  end

  context 'with timing attack mitigation' do
    let(:controller_class) { Hmis::SessionsController }

    def do_login
      hmis_login(user)
    end

    def do_failed_login
      post hmis_user_session_path(hmis_user: { email: user.email, password: 'incorrect' }), headers: { 'HOST' => GraphqlHelpers::HMIS_HOSTNAME }
    end

    def do_nonexistent_user_login
      post hmis_user_session_path(hmis_user: { email: 'nonexistent@example.com', password: 'password' }), headers: { 'HOST' => GraphqlHelpers::HMIS_HOSTNAME }
    end

    def assert_success
      expect(response.status).to eq 200
    end

    def assert_failure
      expect(response.status).to eq 401
    end

    include_context 'with timing attack mitigation'
  end

  context 'with login activity' do
    let(:scope) { 'hmis_user' }
    let(:activity_user) { hmis_user }
    def do_login
      hmis_login(user)
    end

    def do_failed_login
      post hmis_user_session_path(hmis_user: { email: user.email, password: 'incorrect' }), headers: { 'HOST' => GraphqlHelpers::HMIS_HOSTNAME }
    end
    include_context 'with login activity tracking'
  end

  describe 'Un-successful login due to missing CSRF token' do
    before do
      ActionController::Base.allow_forgery_protection = true
    end
    after do
      ActionController::Base.allow_forgery_protection = false
    end
    it 'has correct response code' do
      hmis_login(user)
      expect(response.status).to eq 401
    end
  end

  describe 'Un-successful login due to inactive account' do
    before do
      user.update(active: false)
    end
    after do
      user.update(active: true)
    end
    it 'has correct response' do
      hmis_login(user)
      aggregate_failures 'checking response' do
        expect(response.status).to eq 401
        expect(response.body).to include 'inactive'
        expect(api_query_response.status).to eq 401
      end
    end
  end

  describe 'Account locked after 9 un-successful logins' do
    before(:each) do
      # Devise.maximum_attempts is twice what it should be (see Devise 2FA bug above)
      ((Devise.maximum_attempts / 2) - 1).times do
        post hmis_user_session_path(hmis_user: { email: user.email, password: 'incorrect' }), headers: { 'HOST' => GraphqlHelpers::HMIS_HOSTNAME }
      end
    end
    it 'user should not be locked' do
      expect(user.reload.access_locked?).to be_falsey
    end
    it 'after 10, the user should be locked' do
      post hmis_user_session_path(hmis_user: { email: user.email, password: 'incorrect' }), headers: { 'HOST' => GraphqlHelpers::HMIS_HOSTNAME }
      expect(user.reload.access_locked?).to be_truthy
    end
  end

  describe 'A locked account' do
    before(:each) { user.lock_access! }
    [
      [
        'correct password',
        ->(user, spec) { spec.hmis_login(user) },
      ],
      [
        'incorrect password',
        ->(user, spec) { spec.post spec.hmis_user_session_path(hmis_user: { email: user.email, password: 'incorrect' }) },
      ],
    ].each do |label, login_cb|
      it "fails authentication and indicates the account is locked for login with #{label}" do
        login_cb.call(user, self)
        expect(response.status).to eq(401)
        message = JSON.parse(response.body)
        expect(message.dig('error', 'type')).to eq('locked')
        expect(api_query_response.status).to eq 401
        expect(user.reload.access_locked?).to be_truthy
      end
    end
  end

  describe 'Login with 2FA enabled' do
    before(:each) do
      post hmis_user_session_path(hmis_user: { email: user_2fa.email, password: user_2fa.password }), headers: { 'HOST' => GraphqlHelpers::HMIS_HOSTNAME }
    end

    it 'user failed_attempts should not increment' do
      expect(user_2fa.reload.failed_attempts).to eq 0
    end

    it 'user is expected to enter 2fa' do
      aggregate_failures 'checking response' do
        expect(response.status).to eq 403
        expect(response.body).to include 'mfa_required'
      end
    end

    it 'sets CSRF cookie when prompting for 2FA' do
      expect(cookies['CSRF-Token']).to be_present
    end

    it 'user logs in when correct 2fa entered' do
      post hmis_user_session_path(hmis_user: { otp_attempt: user_2fa.current_otp }), headers: { 'HOST' => GraphqlHelpers::HMIS_HOSTNAME }
      aggregate_failures 'checking response' do
        expect(response.status).to eq 200
        expect(user_2fa.reload.failed_attempts).to eq 0
      end
    end

    it 'user does not log in when incorrect 2fa entered' do
      post hmis_user_session_path(hmis_user: { otp_attempt: '-1' }), headers: { 'HOST' => GraphqlHelpers::HMIS_HOSTNAME }
      aggregate_failures 'checking response' do
        expect(response.status).to eq 403
        expect(response.body).to include 'invalid_code'
        expect(user_2fa.reload.failed_attempts).to eq 2 # double increment bug
      end
    end

    describe 'User does not remember 2FA device' do
      before(:each) do
        post hmis_user_session_path(hmis_user: { otp_attempt: user_2fa.current_otp, remember_device: nil }), headers: { 'HOST' => GraphqlHelpers::HMIS_HOSTNAME }
        sign_out(user_2fa)
        post hmis_user_session_path(hmis_user: { email: user_2fa.email, password: user_2fa.password }), headers: { 'HOST' => GraphqlHelpers::HMIS_HOSTNAME }
      end

      it 'user is expected to enter 2fa' do
        aggregate_failures 'checking response' do
          expect(response.status).to eq 403
          expect(response.body).to include 'mfa_required'
        end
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
      # HMIS frontend currently doesnt send remember_device or device_name
      before { skip('Disabled because of intermittent failues on CI') }
      before(:all) do
        GrdaWarehouse::Config.first_or_create
        GrdaWarehouse::Config.update(bypass_2fa_duration: 30)
        GrdaWarehouse::Config.invalidate_cache
      end
      after(:all) do
        GrdaWarehouse::Config.delete_all
      end

      before(:each) do
        post hmis_user_session_path(hmis_user: { otp_attempt: user_2fa.current_otp, remember_device: true, device_name: 'Test Device' }), headers: { 'HOST' => GraphqlHelpers::HMIS_HOSTNAME }
        delete destroy_hmis_user_session_path
        expect(response.status).to eq 204
        post hmis_user_session_path(hmis_user: { email: user_2fa.email, password: user_2fa.password }), headers: { 'HOST' => GraphqlHelpers::HMIS_HOSTNAME }
      end

      it 'user failed_attempts should not increment' do
        aggregate_failures 'checking response' do
          expect(response.status).to eq 200
          expect(user_2fa.reload.failed_attempts).to eq 0
        end
      end

      it 'user does not have to enter 2fa on log in' do
        aggregate_failures 'checking response' do
          expect(response.status).to eq 200
          expect(response.body).to_not include 'mfa_required'
        end
      end

      it 'user has one memorized device' do
        aggregate_failures 'checking response' do
          expect(response.status).to eq 200
          expect(user_2fa.two_factors_memorized_devices.count).to eq 1
        end
      end

      it 'user has something in memorized device cookie' do
        aggregate_failures 'checking response' do
          expect(response.status).to eq 200
          device_uuid = user_2fa.two_factors_memorized_devices.first.uuid
          jar = ActionDispatch::Cookies::CookieJar.build(request, cookies.to_hash)
          expect(jar.encrypted[:memorized_device]).to eq device_uuid
        end
      end

      it 'user does not have to enter 2fa on log in before device expires' do
        travel_to Time.current + 30.days do
          delete destroy_hmis_user_session_path
          aggregate_failures 'checking response' do
            expect(response.status).to eq 204
            post hmis_user_session_path(hmis_user: { email: user_2fa.email, password: user_2fa.password }), headers: { 'HOST' => GraphqlHelpers::HMIS_HOSTNAME }
            expect(response.status).to eq 200
          end
        end
      end

      it 'user has to reenter 2fa after device expires' do
        travel_to Time.current + 31.days do
          delete destroy_hmis_user_session_path
          aggregate_failures 'checking response' do
            expect(response.status).to eq 204
            post hmis_user_session_path(hmis_user: { email: user_2fa.email, password: user_2fa.password }), headers: { 'HOST' => GraphqlHelpers::HMIS_HOSTNAME }
            expect(response.status).to eq 403
            expect(response.body).to include 'mfa_required'
          end
        end
      end
    end
  end

  describe 'Login from a remembered 2FA device' do
    # Builds the device row and encrypted cookie directly instead of running the remember flow,
    # which is skipped above for CI flakiness.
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
      post hmis_user_session_path(hmis_user: { email: user_2fa.email, password: 'incorrect' }), headers: { 'HOST' => GraphqlHelpers::HMIS_HOSTNAME }

      aggregate_failures 'checking response' do
        expect(response.status).to eq 401
        expect(JSON.parse(response.body).dig('error', 'type')).to eq('invalid')
        expect(api_query_response.status).to eq 401
        expect(user_2fa.reload.failed_attempts).to be_positive
      end
    end

    it 'signs in with the correct password without an OTP prompt' do
      post hmis_user_session_path(hmis_user: { email: user_2fa.email, password: user_2fa.password }), headers: { 'HOST' => GraphqlHelpers::HMIS_HOSTNAME }

      aggregate_failures 'checking response' do
        expect(response.status).to eq 200
        expect(response.body).to_not include 'mfa_required'
        expect(api_query_response.status).to eq 200
      end
    end
  end

  # Stored emails are lowercase (Devise case_insensitive_keys); users may type them with capitals
  describe 'Login with a mixed-case email' do
    def post_login(email:, password:)
      post hmis_user_session_path(hmis_user: { email: email, password: password }),
           headers: { 'HOST' => GraphqlHelpers::HMIS_HOSTNAME }
    end

    context 'without 2FA' do
      # Guards Devise's case_insensitive_keys. find_user only decides whether 2FA runs, so it is
      # not on this path; the 2FA contexts below cover it.
      it 'signs in the same as the lowercase email' do
        expect(user.email.swapcase).not_to eq(user.email)

        post_login(email: user.email.swapcase, password: user.password)

        aggregate_failures 'checking response' do
          expect(response.status).to eq 200
          expect(api_query_response.status).to eq 200
        end
      end
    end

    context 'with 2FA enabled' do
      before do
        post_login(email: user_2fa.email.swapcase, password: user_2fa.password)
      end

      it 'prompts for 2FA the same as the lowercase email, without signing in' do
        aggregate_failures 'checking response' do
          expect(response.status).to eq 403
          expect(response.body).to include 'mfa_required'
          expect(api_query_response.status).to eq 401
        end
      end

      it 'signs in when the correct 2FA code is entered' do
        post hmis_user_session_path(hmis_user: { otp_attempt: user_2fa.current_otp }),
             headers: { 'HOST' => GraphqlHelpers::HMIS_HOSTNAME }

        aggregate_failures 'checking response' do
          expect(response.status).to eq 200
          expect(user_2fa.reload.failed_attempts).to eq 0
          expect(api_query_response.status).to eq 200
        end
      end
    end

    context 'with surrounding whitespace and 2FA enabled' do
      it 'prompts for 2FA the same as the trimmed email' do
        post_login(email: " #{user_2fa.email.swapcase} ", password: user_2fa.password)

        aggregate_failures 'checking response' do
          expect(response.status).to eq 403
          expect(response.body).to include 'mfa_required'
        end
      end
    end
  end

  def api_query_response
    query = <<~GRAPHQL
      query ClientSearch($input: ClientSearchInput!) {
        clientSearch(limit: 100, offset: 0, input: $input) {
          nodes {
            id
          }
        }
      }
    GRAPHQL
    response, = post_graphql(input: { first_name: 'Tester' }) { query }
    response
  end

  describe 'before the HMIS go-live time' do
    before do
      create_access_control(hmis_user, ds1, without_permission: [:can_administer_hmis])
      ds1.update!(hmis_go_live_at: 1.day.from_now)
    end

    it 'refuses the login with 403 no_hmis_access and leaves no HMIS session' do
      hmis_login(user)

      expect(response).to have_http_status(:forbidden)
      expect(JSON.parse(response.body)).to eq('error' => { 'type' => 'no_hmis_access' })
      expect(api_query_response.status).to eq 401
    end

    it 'refuses a two-factor user after a valid code the same way' do
      create_access_control(user_2fa.as_hmis_user, ds1, without_permission: [:can_administer_hmis])
      post hmis_user_session_path(hmis_user: { email: user_2fa.email, password: user_2fa.password }), headers: { 'HOST' => GraphqlHelpers::HMIS_HOSTNAME }
      expect(JSON.parse(response.body).dig('error', 'type')).to eq('mfa_required')

      post hmis_user_session_path(hmis_user: { otp_attempt: user_2fa.current_otp }), headers: { 'HOST' => GraphqlHelpers::HMIS_HOSTNAME }

      expect(response).to have_http_status(:forbidden)
      expect(JSON.parse(response.body).dig('error', 'type')).to eq('no_hmis_access')
      expect(api_query_response.status).to eq 401
    end

    it 'signs in a user who can administer HMIS' do
      add_permissions(hmis_user.access_controls.first, :can_administer_hmis)

      hmis_login(user)

      expect(response).to have_http_status(:ok)
      expect(api_query_response.status).to eq 200
    end

    # The terminal page's only action is sign-out, sent with the CSRF-Token cookie. Refusing the
    # login resets the session, so the cookie has to be reissued on the refusal or that sign-out
    # fails CSRF. allow_forgery_protection is off in test, so it is turned on here.
    it 'reissues the CSRF cookie on a refused login so the terminal page can sign out' do
      ActionController::Base.allow_forgery_protection = true
      begin
        get hmis_user_path, headers: { 'HOST' => ds1.hmis }
        login_token = cookies['CSRF-Token']
        expect(login_token).to be_present

        post hmis_user_session_path(hmis_user: { email: user.email, password: user.password }),
             headers: { 'HOST' => GraphqlHelpers::HMIS_HOSTNAME, 'X-CSRF-Token' => login_token }
        expect(response).to have_http_status(:forbidden)
        refusal_token = cookies['CSRF-Token']
        expect(refusal_token).to be_present

        delete destroy_hmis_user_session_path, headers: { 'X-CSRF-Token' => refusal_token }

        expect(response).to have_http_status(:no_content)
      ensure
        ActionController::Base.allow_forgery_protection = false
      end
    end
  end
end
