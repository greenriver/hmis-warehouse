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

  before(:each) do
    hmis_login(user)
  end

  let(:query) do
    <<~GRAPHQL
      query GetGlobalFeatureFlags {
        globalFeatureFlags {
          id
          esgFundingReportEnabled
          clientExternalIdLabels
        }
      }
    GRAPHQL
  end

  describe 'esgFundingReportEnabled' do
    it 'is false by default' do
      response, result = post_graphql { query }
      expect(response.status).to eq(200), result.inspect
      expect(result.dig('data', 'globalFeatureFlags', 'esgFundingReportEnabled')).to eq(false)
    end

    it 'is true when the feature flag is enabled' do
      AppConfigProperty.create!(key: 'ac_hmis/esg_funding_report_enabled', value_input: 'true')
      response, result = post_graphql { query }
      expect(response.status).to eq(200), result.inspect
      expect(result.dig('data', 'globalFeatureFlags', 'esgFundingReportEnabled')).to eq(true)
    end

    it 'is false when the feature flag is set to a truthy value instead of `true`, such as the string "false"' do
      AppConfigProperty.create!(key: 'ac_hmis/esg_funding_report_enabled', value_input: '"false"')
      response, result = post_graphql { query }
      expect(response.status).to eq(200), result.inspect
      expect(result.dig('data', 'globalFeatureFlags', 'esgFundingReportEnabled')).to eq(false)
    end
  end

  describe 'clientExternalIdLabels' do
    let!(:ds2) { create :hmis_data_source, hmis: 'other.example.com' }

    def flags
      response, result = post_graphql { query }
      expect(response.status).to eq(200), result.inspect
      expect(result['errors']).to be_nil
      result.dig('data', 'globalFeatureFlags')
    end

    it "lists the current data source's labels in position order" do
      create(:external_id_type, data_source: ds1, namespace: 'legacy_a', label: 'Legacy ID (A)', position: 2)
      create(:external_id_type, data_source: ds2, namespace: 'legacy_c', label: 'Legacy ID (C)', position: 3)
      create(:external_id_type, data_source: ds1, namespace: 'legacy_b', label: 'Legacy ID (B)', position: 1)

      expect(flags['clientExternalIdLabels']).to eq(['Legacy ID (B)', 'Legacy ID (A)'])
    end

    it 'lists labels with the same position in id order' do
      # Created with the higher id first, so neither insertion nor label order matches id order
      create(:external_id_type, id: 1_000_002, data_source: ds1, namespace: 'legacy_a', label: 'Legacy ID (A)', position: 1)
      create(:external_id_type, id: 1_000_001, data_source: ds1, namespace: 'legacy_b', label: 'Legacy ID (B)', position: 1)

      expect(flags['clientExternalIdLabels']).to eq(['Legacy ID (B)', 'Legacy ID (A)'])
    end

    it 'is empty when no types are configured' do
      expect(flags['clientExternalIdLabels']).to eq([])
    end
  end
end

RSpec.configure do |c|
  c.include GraphqlHelpers
end
