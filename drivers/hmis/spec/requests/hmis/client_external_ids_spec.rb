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

  let!(:ds2) { create :hmis_data_source, hmis: 'other.example.com' }
  let!(:access_control) { create_access_control(hmis_user, p1, without_permission: :can_view_restricted_clients) }
  let!(:client) { create :hmis_hud_client, first_name: 'Quentin', last_name: 'Zzholder', data_source: ds1, with_enrollment_at: p1 }

  let(:configured_types) do
    [
      { 'data_source_id' => ds1.id, 'namespace' => 'legacy_a', 'label' => 'Legacy ID (A)', 'url_template' => 'https://example.com/c/{value}' },
      { 'data_source_id' => ds1.id, 'namespace' => 'legacy_b', 'label' => 'Legacy ID (B)' },
      { 'data_source_id' => ds2.id, 'namespace' => 'legacy_c', 'label' => 'Legacy ID (C)' },
    ]
  end

  let(:query) do
    <<~GRAPHQL
      query GetClientExternalIds($id: ID!) {
        client(id: $id) {
          firstName
          externalIds { id identifier url label type }
        }
      }
    GRAPHQL
  end

  before(:each) do
    hmis_login(user)
  end

  def configure_types(types = configured_types)
    AppConfigProperty.create!(key: HmisExternalApis::ClientExternalIdConfiguration::KEY, value: types)
  end

  def add_external_id(namespace, value, source: client)
    create(:legacy_external_id, source: source, namespace: namespace, value: value)
  end

  def client_payload(record = client)
    response, result = post_graphql(id: record.id) { query }
    expect(response.status).to eq(200), result.inspect
    result.dig('data', 'client')
  end

  def configured_entries(record = client)
    client_payload(record)['externalIds'].select { |entry| entry['type'] == 'EXTERNAL_ID' }
  end

  describe 'Client.externalIds with configured types' do
    before { configure_types }

    it 'lists each configured ID after the built-in ones, in configured order' do
      add_external_id('legacy_b', 'B-1')
      add_external_id('legacy_a', 'A 1')
      add_external_id('legacy_a', 'A2')

      entries = client_payload['externalIds']

      expect(entries.map { |entry| entry['type'] }).to eq(['CLIENT_ID', 'PERSONAL_ID', 'WAREHOUSE_ID', 'EXTERNAL_ID', 'EXTERNAL_ID', 'EXTERNAL_ID'])
      expect(entries.drop(3).map { |entry| entry.values_at('label', 'identifier', 'url') }).to eq(
        [
          ['Legacy ID (A)', 'A 1', 'https://example.com/c/A%201'],
          ['Legacy ID (A)', 'A2', 'https://example.com/c/A2'],
          ['Legacy ID (B)', 'B-1', nil],
        ],
      )
    end

    it 'gives the same value in two namespaces different ids' do
      add_external_id('legacy_a', '48481')
      add_external_id('legacy_b', '48481')

      expect(configured_entries.map { |entry| entry['id'] }).to eq(['external_id:legacy_a:48481', 'external_id:legacy_b:48481'])
    end

    it 'keeps the id format of built-in and MCI entries, including an empty MCI ID' do
      allow(HmisExternalApis::AcHmis::Mci).to receive(:enabled?).and_return(true)

      ids = client_payload['externalIds'].map { |entry| entry['id'] }

      expect(ids).to eq(["client_id:#{client.id}", "personal_id:#{client.personal_id}", "warehouse_id:#{client.warehouse_id}", 'mci_id:'])
    end

    it 'keeps the id of an MCI ID and lists it ahead of configured IDs' do
      mci = create(:mci_external_id, source: client, value: '55501')
      add_external_id('legacy_a', 'A1')

      ids = client_payload['externalIds'].map { |entry| entry['id'] }

      expect(ids).to eq(["client_id:#{client.id}", "personal_id:#{client.personal_id}", "warehouse_id:#{client.warehouse_id}", "mci_id:#{mci.value}", 'external_id:legacy_a:A1'])
    end

    it 'omits unconfigured namespaces, types of another data source and types without IDs' do
      add_external_id('legacy_a', 'A1')
      add_external_id('legacy_other', 'X1')
      add_external_id('legacy_c', 'C1')

      expect(configured_entries.map { |entry| entry.values_at('label', 'identifier') }).to eq([['Legacy ID (A)', 'A1']])
    end

    it "lists the IDs on a restricted client's profile for a user who can't view its name" do
      add_external_id('legacy_a', 'A1')
      create(:hmis_restricted_record, restrictable: client, data_source: ds1)

      payload = client_payload

      expect(payload['firstName']).to eq(client.masked_name)
      expect(payload['externalIds'].map { |entry| entry['identifier'] }).to include('A1')
    end

    it 'reads the configuration once for a request resolving several clients' do
      other = create(:hmis_hud_client, data_source: ds1, with_enrollment_at: p1)
      add_external_id('legacy_a', 'A1')
      add_external_id('legacy_a', 'A2', source: other)
      reads = []
      # Counts query cache hits too, so a re-read within the request is seen
      collect = lambda do |*, payload|
        reads << payload[:sql] if payload[:binds].to_a.any? { |bind| bind.try(:value) == HmisExternalApis::ClientExternalIdConfiguration::KEY }
      end

      response, result = ActiveSupport::Notifications.subscribed(collect, 'sql.active_record') do
        post_graphql(first: client.id, second: other.id) do
          <<~GRAPHQL
            query TwoClients($first: ID!, $second: ID!) {
              first: client(id: $first) { externalIds { identifier } }
              second: client(id: $second) { externalIds { identifier } }
            }
          GRAPHQL
        end
      end

      expect(reads.size).to eq(1)
      expect(response.status).to eq(200), result.inspect
      identifiers = result['data'].values.map { |node| node['externalIds'].last['identifier'] }
      expect(identifiers).to eq(['A1', 'A2'])
    end
  end

  describe 'Client.externalIds with an invalid configuration' do
    before do
      types = [configured_types.first, { 'data_source_id' => ds1.id, 'namespace' => 'legacy_b' }]
      AppConfigProperty.new(key: HmisExternalApis::ClientExternalIdConfiguration::KEY, value: types).save!(validate: false)
    end

    it 'returns the built-in IDs for two clients and reports the configuration once' do
      other = create(:hmis_hud_client, data_source: ds1, with_enrollment_at: p1)
      add_external_id('legacy_a', 'A1')
      add_external_id('legacy_a', 'A2', source: other)
      expect(Sentry).to receive(:capture_exception).once.with(an_instance_of(HmisExternalApis::ClientExternalIdConfiguration::Misconfiguration))

      response, result = post_graphql(first: client.id, second: other.id) do
        <<~GRAPHQL
          query TwoClients($first: ID!, $second: ID!) {
            first: client(id: $first) { externalIds { type } }
            second: client(id: $second) { externalIds { type } }
          }
        GRAPHQL
      end

      expect(response.status).to eq(200), result.inspect
      types = result['data'].values.map { |node| node['externalIds'].map { |entry| entry['type'] } }
      expect(types).to eq([['CLIENT_ID', 'PERSONAL_ID', 'WAREHOUSE_ID']] * 2)
    end
  end

  describe 'Client.externalIds without configured types' do
    it "does not load the client's full external ID list" do
      add_external_id('legacy_a', 'A1')
      statements = []
      subscriber = ->(*, payload) { statements << payload[:sql] }

      entries = ActiveSupport::Notifications.subscribed(subscriber, 'sql.active_record') { client_payload['externalIds'] }

      expect(entries.map { |entry| entry['type'] }).to eq(['CLIENT_ID', 'PERSONAL_ID', 'WAREHOUSE_ID'])
      external_id_reads = statements.grep(/FROM "external_ids"/)
      expect(external_id_reads.reject { |sql| sql.include?('"external_ids"."namespace"') }).to eq([])
    end
  end
end

RSpec.configure do |c|
  c.include GraphqlHelpers
end
