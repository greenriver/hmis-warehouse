###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'

# Devise-only. The okta callback route is drawn only when OKTA_DOMAIN and HMIS_OKTA_CLIENT_ID are set
# at boot, so this spec draws its own.
#
# The wrapper is here because a controller spec resolves its described_class when the file loads, and
# under jwt config/application.rb keeps the autoloader from loading this controller.
if AuthMethod.devise?
  RSpec.describe Hmis::Users::OmniauthCallbacksController, :devise_only, type: :controller do
    routes do
      ActionDispatch::Routing::RouteSet.new.tap do |route_set|
        route_set.draw { get 'okta' => 'hmis/users/omniauth_callbacks#okta' }
      end
    end

    let(:user) { create(:user).as_hmis_user }
    let(:previously_impersonated) { create(:user) }

    before do
      allow(ENV).to receive(:fetch).and_call_original
      allow(ENV).to receive(:fetch).with('HMIS_HOSTNAME').and_return('hmis.example.test')
      request.env['devise.mapping'] = Devise.mappings[:hmis_user]
      request.env['omniauth.auth'] = OmniAuth::AuthHash.new(
        provider: 'hmis_okta',
        uid: 'okta-uid-1',
        info: { email: user.email, first_name: user.first_name, last_name: user.last_name },
        extra: { raw_info: {} },
        credentials: {},
      )
    end

    it 'signs the user in with no impersonation left over in the session' do
      session[:impersonated_hmis_user_id] = previously_impersonated.id

      get :okta

      aggregate_failures do
        expect(response).to redirect_to('https://hmis.example.test')
        expect(controller.warden.user(:hmis_user)).to eq(user)
        expect(session.to_hash).not_to have_key('impersonated_hmis_user_id')
      end
    end
  end
end
