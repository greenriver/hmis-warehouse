###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Admin user impersonation and Superset sessions', type: :request do
  let(:impersonator_role) { create(:admin_role, can_impersonate_users: true) }
  let(:admin) { create(:user).tap { |u| u.legacy_roles << impersonator_role } }
  let(:target) { create(:user) }
  let(:superset_logout) { 'https://superset.example.com/logout/?next=http%3A%2F%2Fwww.example.com%2F' }

  def stub_superset(available:, user_access: [])
    allow(Superset).to receive(:superset_base_url).and_return('https://superset.example.com')
    allow(Superset).to receive(:available?).and_return(available)
    allow(Superset).to receive(:available_to_user?) { |user| user_access.include?(user) }
  end

  def become(user)
    post impersonate_admin_user_path(admin, become_id: user.id)
  end

  before { sign_in admin }

  context 'with Devise', :devise_only do
    let(:oauth_app) do
      Doorkeeper::Application.create!(
        name: 'superset',
        redirect_uri: 'https://superset.example.com/oauth-authorized/The%20Warehouse',
        scopes: 'user_data',
      )
    end

    # Approves Doorkeeper's consent form, which is the step that issues Superset its grant.
    def log_in_to_superset
      post oauth_authorization_path, params: {
        client_id: oauth_app.uid,
        redirect_uri: oauth_app.redirect_uri,
        response_type: 'code',
        scope: 'user_data',
      }
      expect(response.location).to start_with(oauth_app.redirect_uri)
    end

    before { stub_superset(available: true, user_access: [admin, target]) }

    describe 'Become' do
      it 'redirects through the Superset logout after a Superset login in this session' do
        log_in_to_superset

        become(target)

        expect(response).to redirect_to(superset_logout)
      end

      it 'redirects to root without a Superset login in this session, even when both users have Superset access' do
        become(target)

        expect(response).to redirect_to(root_path)
      end
    end

    describe 'Stop impersonating' do
      it 'redirects through the Superset logout after a Superset login while impersonating' do
        become(target)
        log_in_to_superset

        post stop_impersonating_admin_users_path

        expect(response).to redirect_to(superset_logout)
      end

      it 'redirects to root without a Superset login in this session' do
        become(target)

        post stop_impersonating_admin_users_path

        expect(response).to redirect_to(root_path)
      end

      it 'redirects to root when the Superset login was already ended by Become' do
        log_in_to_superset
        become(target)

        post stop_impersonating_admin_users_path

        expect(response).to redirect_to(root_path)
      end
    end

    describe 'Stop impersonating when a request that read the session earlier writes it back afterwards' do
      include SessionStoreHelpers

      # The keepalive answers 401 without a signed-in user.
      def signed_in?
        post session_keepalive_path, xhr: true
        response.status == 200
      end

      let!(:sid) do
        become(target)
        current_session_id
      end
      let!(:session_while_impersonating) { read_stored_session(sid) }

      it 'keeps the admin signed in when nothing is written back (control)' do
        post stop_impersonating_admin_users_path

        expect(signed_in?).to be(true)
      end

      it 'signs the session out instead of resuming the impersonation' do
        expect(session_while_impersonating).to include('impersonated_user_id' => target.id)
        post stop_impersonating_admin_users_path
        write_stored_session(sid, session_while_impersonating)

        expect(signed_in?).to be(false)
      end
    end

    describe 'sign-out while impersonating' do
      it 'redirects through the Superset logout after a Superset login, even when neither user has Superset access' do
        stub_superset(available: true)
        become(target)
        log_in_to_superset

        delete destroy_user_session_path

        expect(response).to redirect_to(superset_logout)
      end

      it 'redirects through the Superset logout when the true user has Superset access' do
        stub_superset(available: true, user_access: [admin])
        become(target)

        delete destroy_user_session_path

        expect(response).to redirect_to(superset_logout)
      end

      it 'redirects to root without a Superset login when only the impersonated user has Superset access' do
        stub_superset(available: true, user_access: [target])
        become(target)

        delete destroy_user_session_path

        expect(response).to redirect_to(root_url)
      end

      it 'signs out of the Okta session of the true user' do
        create(
          :oauth_identity,
          user: admin,
          provider: 'wh_okta',
          raw_info: { 'id_token' => 'tok', 'id_info' => { 'iss' => 'https://okta.example.com' } },
        )
        jar = ActionDispatch::Request.new(Rails.application.env_config.deep_dup).cookie_jar
        jar.signed[:active_provider] = 'wh_okta'
        cookies[:active_provider] = jar[:active_provider]
        become(target)

        delete destroy_user_session_path

        expect(response.location).to start_with('https://okta.example.com/v1/logout?')
        expect(response.location).to include('id_token_hint=tok')
      end
    end
  end

  context 'with JWT', :jwt_only do
    before do
      allow(admin).to receive(:training_required?).and_return(false)
      allow(admin).to receive(:pending_compliance_requirements).and_return([])
      allow(User).to receive(:find_or_create_from_jwt).and_return(admin)
    end

    it 'redirects Become to root under JWT even when Superset is available' do
      stub_superset(available: true, user_access: [admin, target])

      become(target)

      expect(response).to redirect_to(root_path)
    end

    it 'redirects Stop impersonating to root under JWT' do
      become(target)

      post stop_impersonating_admin_users_path

      expect(response).to redirect_to(root_path)
    end
  end
end
