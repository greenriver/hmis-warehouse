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

    describe 'with a projectGroups rule' do
      let(:group_input) do
        {
          'item' => [
            { 'type' => 'STRING', 'link_id' => 'q1', 'text' => 'Question', 'custom_rule' => { 'variable' => 'projectGroups', 'operator' => 'INCLUDE', 'value' => 'mar' } },
          ],
        }.to_json
      end

      it 'accepts a slug of a group in the user data source' do
        create(:hmis_project_group, data_source: ds1, slug: 'mar')

        response, result = post_graphql(input: group_input) { query }

        expect(response.status).to eq(200), result.inspect
        expect(result.dig('data', 'parsedFormDefinition', 'errors')).to eq([])
        expect(result.dig('data', 'parsedFormDefinition', 'definition', 'item').map { |i| i['linkId'] }).to eq(['q1'])
      end

      it 'rejects a slug that only exists in another data source' do
        create(:hmis_project_group, data_source: create(:hmis_data_source), slug: 'mar')

        response, result = post_graphql(input: group_input) { query }

        expect(response.status).to eq(200), result.inspect
        expect(result.dig('data', 'parsedFormDefinition', 'definition')).to be_nil
        expect(result.dig('data', 'parsedFormDefinition', 'errors')).to eq(["Item 'q1' references unknown project group 'mar'"])
      end
    end
  end

  context 'when the user cannot configure forms' do
    let!(:access_control) { create_access_control(hmis_user, ds1, with_permission: [:can_view_project], without_permission: [:can_configure_data_collection]) }

    it 'denies access and returns no definition' do
      expect_access_denied post_graphql(input: input) { query }
    end
  end
end
