###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'system status', type: :request do
  describe 'exception' do
    it 'returns 404 for /system_status/exception' do
      get '/system_status/exception'

      expect(response).to have_http_status(:not_found)
      expect(response.body).to be_empty
    end

    it 'returns 404 for /hmis/system_status/exception' do
      get '/hmis/system_status/exception'

      expect(response).to have_http_status(:not_found)
      expect(response.body).to be_empty
    end

    ['production', 'staging'].each do |env_name|
      it "returns 404 for /system_status/exception in #{env_name}" do
        allow(Rails).to receive(:env).and_return(ActiveSupport::EnvironmentInquirer.new(env_name))

        get '/system_status/exception'

        expect(response).to have_http_status(:not_found)
        expect(response.body).to be_empty
      end
    end

    # The test env re-raises RuntimeError, so this proves the action still raises rather than being removed
    it 'raises the forced exception in development' do
      allow(Rails.env).to receive(:development?).and_return(true)

      expect { get '/system_status/exception' }.to raise_error(RuntimeError, 'A forced exception for testing purposes.')
    end
  end

  it 'returns OK for /system_status/operational' do
    get '/system_status/operational'

    expect(response).to have_http_status(:ok)
    expect(response.body).to eq('OK')
  end
end
