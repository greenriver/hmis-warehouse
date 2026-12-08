###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Doorkeeper token owner while impersonating', :devise_only, type: :request do
  let(:impersonator_role) { create(:admin_role, can_impersonate_users: true) }
  let(:admin) { create(:user, superset_roles: ['Report Runner', 'Report Creator']).tap { |u| u.legacy_roles << impersonator_role } }
  let(:target) { create(:user, superset_roles: ['Report Runner']) }
  let(:oauth_app) do
    Doorkeeper::Application.create!(
      name: 'superset',
      redirect_uri: 'https://superset.example.test/oauth-authorized/The%20Warehouse',
      scopes: 'user_data',
    )
  end

  def authorize!
    post oauth_authorization_path, params: {
      client_id: oauth_app.uid,
      redirect_uri: oauth_app.redirect_uri,
      response_type: 'code',
      scope: 'user_data',
    }
  end

  # Superset exchanges the code and reads user data server-to-server, without the admin's cookies.
  def user_data_for_new_superset_login
    authorize!
    code = Rack::Utils.parse_query(URI(response.location).query).fetch('code')
    superset = open_session
    superset.post oauth_token_path, params: {
      grant_type: 'authorization_code',
      code: code,
      client_id: oauth_app.uid,
      client_secret: oauth_app.plaintext_secret,
      redirect_uri: oauth_app.redirect_uri,
    }
    token = superset.response.parsed_body.fetch('access_token')
    superset.get '/oauth/user-data', headers: { 'Authorization' => "Bearer #{token}" }
    superset.response.parsed_body
  end

  def become(user)
    post impersonate_admin_user_path(admin, become_id: user.id)
    expect(response).to redirect_to(root_path)
  end

  before { sign_in admin }

  it 'returns the impersonated user and their superset roles' do
    become(target)

    expect(user_data_for_new_superset_login).to include(
      'id' => target.id,
      'email' => target.email,
      'superset_roles' => ['Report Runner'],
    )
  end

  it 'returns the admin when not impersonating' do
    expect(user_data_for_new_superset_login).to include('id' => admin.id, 'email' => admin.email)
  end

  it 'returns the admin when the target is a Green River email with empty superset roles and the admin is not' do
    admin.update_column(:email, 'admin@example.org')
    target.update!(superset_roles: [])
    target.update_column(:email, 'target@greenriver.org')
    become(target)

    expect(user_data_for_new_superset_login).to include('id' => admin.id, 'email' => admin.email)
  end

  it 'returns the admin when can_impersonate_users was revoked after impersonation started' do
    become(target)
    impersonator_role.update!(can_impersonate_users: false)

    expect(user_data_for_new_superset_login).to include('id' => admin.id, 'email' => admin.email)
  end

  describe 'audit trail' do
    let(:doorkeeper_logs) { ActivityLog.where(controller_name: 'doorkeeper/authorizations') }

    it 'records an activity log with the admin as user and the target as item when the grant is issued while impersonating' do
      become(target)

      expect { authorize! }.to change(doorkeeper_logs, :count).by(1)

      log = doorkeeper_logs.last
      expect(log).to have_attributes(
        user_id: admin.id,
        item_model: 'User',
        item_id: target.id,
        title: "OAuth authorization for #{oauth_app.name} while impersonating",
        action_name: 'create',
        ip_address: '127.0.0.1',
      )
      expect(log.session_hash).to be_present
    end

    it 'names neither the target\'s name nor email in the title' do
      become(target)
      authorize!

      expect(doorkeeper_logs.last.title).not_to include(target.email, target.name)
    end

    it 'issues no authorization code when the audit row cannot be written' do
      become(target)
      allow_any_instance_of(ActivityLog).to receive(:valid?).and_return(false)

      authorize!

      expect(response).to have_http_status(:unprocessable_content)
      expect(response.location).to be_nil
    end

    it 'records no activity log for the target when not impersonating' do
      expect { authorize! }.not_to change(doorkeeper_logs, :count)
    end

    it 'records no activity log when the consent page is only viewed' do
      become(target)

      expect do
        get oauth_authorization_path, params: {
          client_id: oauth_app.uid,
          redirect_uri: oauth_app.redirect_uri,
          response_type: 'code',
          scope: 'user_data',
        }
      end.not_to change(doorkeeper_logs, :count)
      expect(response).to have_http_status(:ok)
    end
  end
end
