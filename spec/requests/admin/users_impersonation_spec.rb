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

  before { sign_in admin }

  context 'with Devise', :devise_only do
    it 'redirects Become through the Superset logout when Superset is available' do
      stub_superset(available: true, user_access: [admin])

      post impersonate_admin_user_path(admin, become_id: target.id)

      expect(response).to redirect_to(superset_logout)
    end

    it 'redirects Become through the Superset logout when Superset is available to neither user' do
      stub_superset(available: true)

      post impersonate_admin_user_path(admin, become_id: target.id)

      expect(response).to redirect_to(superset_logout)
    end

    it 'redirects Become to root when Superset is not available' do
      stub_superset(available: false, user_access: [admin, target])

      post impersonate_admin_user_path(admin, become_id: target.id)

      expect(response).to redirect_to(root_path)
    end

    it 'redirects Stop impersonating through the Superset logout when Superset is available' do
      post impersonate_admin_user_path(admin, become_id: target.id)
      stub_superset(available: true, user_access: [admin])

      post stop_impersonating_admin_users_path

      expect(response).to redirect_to(superset_logout)
    end

    it 'redirects Stop impersonating through the Superset logout when Superset is available to neither user' do
      post impersonate_admin_user_path(admin, become_id: target.id)
      stub_superset(available: true)

      post stop_impersonating_admin_users_path

      expect(response).to redirect_to(superset_logout)
    end

    it 'redirects Stop impersonating to root when Superset is not available' do
      post impersonate_admin_user_path(admin, become_id: target.id)
      stub_superset(available: false, user_access: [admin, target])

      post stop_impersonating_admin_users_path

      expect(response).to redirect_to(root_path)
    end

    it 'redirects sign-out through the Superset logout while impersonating when Superset is available' do
      post impersonate_admin_user_path(admin, become_id: target.id)
      stub_superset(available: true, user_access: [target])

      delete destroy_user_session_path

      expect(response).to redirect_to(superset_logout)
    end

    it 'redirects sign-out through the Superset logout while impersonating when Superset is available to neither user' do
      post impersonate_admin_user_path(admin, become_id: target.id)
      stub_superset(available: true)

      delete destroy_user_session_path

      expect(response).to redirect_to(superset_logout)
    end

    it 'redirects sign-out to root while impersonating when Superset is not available' do
      post impersonate_admin_user_path(admin, become_id: target.id)
      stub_superset(available: false, user_access: [admin, target])

      delete destroy_user_session_path

      expect(response).to redirect_to(root_url)
    end

    it 'signs out of the Okta session of the true user while impersonating' do
      create(
        :oauth_identity,
        user: admin,
        provider: 'wh_okta',
        raw_info: { 'id_token' => 'tok', 'id_info' => { 'iss' => 'https://okta.example.com' } },
      )
      jar = ActionDispatch::Request.new(Rails.application.env_config.deep_dup).cookie_jar
      jar.signed[:active_provider] = 'wh_okta'
      cookies[:active_provider] = jar[:active_provider]
      stub_superset(available: false)
      post impersonate_admin_user_path(admin, become_id: target.id)

      delete destroy_user_session_path

      expect(response.location).to start_with('https://okta.example.com/v1/logout?')
      expect(response.location).to include('id_token_hint=tok')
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

      post impersonate_admin_user_path(admin, become_id: target.id)

      expect(response).to redirect_to(root_path)
    end
  end
end
