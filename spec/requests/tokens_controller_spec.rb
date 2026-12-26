###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'

RSpec.describe TokensController, type: :request do
  let(:user) { create(:acl_user) }
  let(:role) { create(:admin_role) }
  let(:client) { create(:fixed_destination_client) }
  let(:token) { Token.tokenize(client_notes_path(client_id: client.id)) }

  before do
    create(:warehouse_client, source: create(:authoritative_hud_client), destination: client)
    GrdaWarehouse::ClientNotes::ChronicJustification.create!(client: client, user: create(:user), note: 'Slept at the depot')
    Collection.maintain_system_groups
  end

  it 'requires a signed-out visitor to sign in' do
    expect_unauthenticated_warehouse_request { get token_path(token.token) }
  end

  it 'leads a user with access to the client to its notes' do
    setup_access_control(user, role, Collection.system_collection(:data_sources))
    sign_in user

    get token_path(token.token)
    expect(response).to redirect_to(client_notes_path(client_id: client.id))
    follow_redirect!

    expect(response.body).to include('Slept at the depot')
  end

  it 'does not show the notes to a user who can edit notes but has no access to the client' do
    setup_access_control(user, role, create(:collection))
    sign_in user

    get token_path(token.token)
    follow_redirect!

    expect(response).to have_http_status(:not_found)
  end
end
