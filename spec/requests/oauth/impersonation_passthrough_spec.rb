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

  it 'returns the admin when the target is a Green River email with empty superset roles' do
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
end
