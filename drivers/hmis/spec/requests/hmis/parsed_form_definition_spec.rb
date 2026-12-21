###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'
require_relative 'login_and_permissions'
require_relative '../../support/hmis_base_setup'

RSpec.describe Hmis::GraphqlController, type: :request do
  include_context 'hmis base setup'

  let(:input) { { 'item' => [{ 'type' => 'STRING', 'link_id' => 'q1', 'text' => 'Question' }] }.to_json }
  let(:query) do
    <<~GRAPHQL
      query ParsedFormDefinition($input: String!) {
        parsedFormDefinition(input: $input) {
          definition {
            item {
              linkId
            }
          }
          errors
        }
      }
    GRAPHQL
  end

  before(:each) do
    hmis_login(user)
  end

  context 'when the user can configure forms' do
    let!(:access_control) { create_access_control(hmis_user, ds1, with_permission: [:can_configure_data_collection]) }

    it 'returns the parsed definition' do
      response, result = post_graphql(input: input) { query }

      expect(response.status).to eq(200), result.inspect
      expect(result.dig('data', 'parsedFormDefinition', 'errors')).to eq([])
      expect(result.dig('data', 'parsedFormDefinition', 'definition', 'item').map { |i| i['linkId'] }).to eq(['q1'])
    end
  end

  context 'when the user cannot configure forms' do
    let!(:access_control) { create_access_control(hmis_user, ds1, with_permission: [:can_view_project], without_permission: [:can_configure_data_collection]) }

    it 'denies access and returns no definition' do
      expect_access_denied post_graphql(input: input) { query }
    end
  end
end
