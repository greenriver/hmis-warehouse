###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'
require 'webmock/rspec'

RSpec.describe HmisExternalApis::ExternalId, type: :model do
  let(:ds1) { create :hmis_data_source }
  let(:client) { create :hmis_hud_client, data_source: ds1 }
  let(:external_id) { create :mci_external_id, source: client, value: '87654321' }

  it 'injects has_many' do
    expect(client.external_ids).to contain_exactly(external_id)
  end

  describe 'injected search' do
    it 'includes client with matching external ID' do
      results = Hmis::Hud::Client.matching_search_term(external_id.value)
      expect(results).to contain_exactly(client)
    end

    # per discussion with team, we do not support alphanumeric external IDs at this time
    # https://github.com/greenriver/hmis-warehouse/pull/3459#discussion_r1321662558
    # it 'includes client with matching external ID (alphanumeric)' do
    #   external_id.update(value: 'abcdefg1234567')
    #   results = Hmis::Hud::Client.matching_search_term(external_id.value)
    #   expect(results).to contain_exactly(client)
    # end

    it 'does not include client if ID is not an exact match' do
      results = Hmis::Hud::Client.matching_search_term("#{external_id.value}foo")
      expect(results).to be_empty
    end
  end

  describe 'rows without a remote credential' do
    let(:other_client) { create :hmis_hud_client, data_source: ds1 }

    it 'keeps several values in one namespace for a client' do
      create(:legacy_external_id, source: client, value: '111')
      create(:legacy_external_id, source: client, value: '222')

      expect(client.external_ids.pluck(:value)).to contain_exactly('111', '222')
    end

    it 'rejects a value another client holds in the same namespace' do
      create(:legacy_external_id, source: client, value: '111')

      expect { create(:legacy_external_id, source: other_client, value: '111') }.to raise_error(ActiveRecord::RecordNotUnique)
    end

    it 'saves a value another client holds in a different namespace' do
      create(:legacy_external_id, source: client, value: '111')
      create(:legacy_external_id, source: other_client, value: '111', namespace: 'legacy_b')

      expect(other_client.external_ids.pluck(:namespace, :value)).to eq([['legacy_b', '111']])
    end

    [
      HmisExternalApis::AcHmis::Mci::SYSTEM_ID,
      HmisExternalApis::AcHmis::WarehouseChangesJob::NAMESPACE,
      HmisExternalApis::AcHmis::Mper::SYSTEM_ID,
    ].each do |namespace|
      it "requires a remote credential for #{namespace}" do
        record = build(:external_id, source: client, namespace: namespace)

        expect(record).to be_invalid
        expect(record.errors.attribute_names).to eq([:remote_credential])
      end
    end
  end

  describe '.non_mci' do
    it 'returns every row outside the MCI namespaces, including rows without a namespace' do
      create(:mci_external_id, source: client)
      create(:mci_unique_id_external_id, source: client)
      legacy = create(:legacy_external_id, source: client)
      unnamespaced = create(:external_id, source: client)
      expect(unnamespaced.namespace).to be_nil

      expect(described_class.non_mci).to contain_exactly(legacy, unnamespaced)
    end
  end

  describe 'search by configured ID types' do
    let!(:ds2) { create :hmis_data_source }
    let!(:configuration) do
      AppConfigProperty.create!(
        key: HmisExternalApis::ClientExternalIdConfiguration::KEY,
        value: [
          { 'data_source_id' => ds1.id, 'namespace' => 'legacy_a', 'label' => 'Legacy ID (A)' },
          { 'data_source_id' => ds1.id, 'namespace' => 'legacy_b', 'label' => 'Legacy ID (B)' },
          { 'data_source_id' => ds2.id, 'namespace' => 'legacy_c', 'label' => 'Legacy ID (C)' },
        ],
      )
    end

    def client_named(last_name, data_source: ds1)
      create(:hmis_hud_client, data_source: data_source, first_name: 'Quentin', last_name: last_name)
    end

    def holder(value, namespace: 'legacy_a', client: client_named('Zzholder'))
      create(:legacy_external_id, source: client, value: value, namespace: namespace)
      client
    end

    def search(text)
      Hmis::Hud::Client.matching_search_term(text).to_a
    end

    it 'finds a client by ID' do
      match = holder('48481')

      expect(search('48481')).to eq([match])
    end

    it 'finds the clients holding a value in different namespaces' do
      first = holder('48481')
      second = holder('48481', namespace: 'legacy_b')

      expect(search('48481')).to contain_exactly(first, second)
    end

    it 'returns both clients when a value equals another client id' do
      other = client_named('Zzother')
      match = holder(other.id.to_s)

      expect(search(other.id.to_s)).to contain_exactly(match, other)
    end

    { 'AB 123' => 'AB 123', 'AB/123' => 'AB/123', 'ab123' => 'AB123' }.each do |term, stored|
      it "finds the value #{stored} for the term #{term}" do
        match = holder(stored)

        expect(search(term)).to eq([match])
      end
    end

    it 'finds a lower case value for an upper case term' do
      match = holder('ab123')

      expect(search('AB123')).to eq([match])
    end

    it 'matches only the whole value, without zero padding' do
      holder('48481')

      expect(search('0048481')).to eq([])
      expect(search('4848')).to eq([])
    end

    it 'ignores a row in an unconfigured namespace' do
      holder('48481', namespace: 'legacy_z')

      expect(search('48481')).to eq([])
    end

    it "matches a namespace only to clients in its type's data source" do
      holder('48481', namespace: 'legacy_c')
      match = holder('48482', namespace: 'legacy_c', client: client_named('Zzother', data_source: ds2))

      expect(search('48481')).to eq([])
      expect(search('48482')).to eq([match])
    end

    it 'still finds a name when a client outside the searched set holds it as an ID' do
      named = client_named('Smith')
      holder('SMITH', namespace: 'legacy_c', client: client_named('Zzholder', data_source: ds2))

      expect(Hmis::Hud::Client.where(data_source_id: ds1.id).matching_search_term('smith').to_a).to eq([named])
    end

    it 'builds the same name search as an unconfigured installation when no ID matches' do
      named = client_named('Smith')
      holder('48481')
      configured_sql = Hmis::Hud::Client.matching_search_term('smith').to_sql
      expect(search('smith')).to eq([named])

      configuration.destroy!
      expect(configured_sql).to eq(Hmis::Hud::Client.matching_search_term('smith').to_sql)
    end

    it 'returns ID matches ahead of name matches' do
      named = client_named('Smith')
      match = holder('SMITH')

      expect(search('smith')).to eq([match, named])
    end

    it 'returns a client matching by ID and by name once' do
      match = holder('SMITH', client: client_named('Smith'))

      expect(search('smith')).to eq([match])
    end

    it 'finds a two-letter ID' do
      match = holder('QZ')

      expect(search('qz')).to eq([match])
    end

    it 'finds an ID shaped like a DOB' do
      match = holder('01/02/2003')

      expect(search('01/02/2003')).to eq([match])
    end

    it 'returns only the ids of clients in the current relation' do
      match = holder('48481')
      holder('48481', namespace: 'legacy_b')

      expect(Hmis::Hud::Client.where(id: match.id).client_ids_for_external_id('48481')).to eq([match.id])
    end

    it 'keeps the value out of the lookup SQL text' do
      holder('48481')
      statements = []
      collect = ->(*, payload) { statements << payload[:sql] }

      ActiveSupport::Notifications.subscribed(collect, 'sql.active_record') { search('48481') }

      lookups = statements.grep(/"external_ids"/)
      expect(lookups).not_to eq([])
      expect(lookups.grep(/48481/)).to eq([])
    end

    it 'finds the enrollment of a named client when a client outside the project holds the name as an ID' do
      project = create(:hmis_hud_project, data_source: ds1)
      enrollment = create(:hmis_hud_enrollment, data_source: ds1, project: project, client: client_named('Smith'))
      create(:hmis_hud_enrollment, data_source: ds1, client: holder('SMITH'))

      results = Hmis::Hud::Enrollment.where(project_pk: project.id).matching_search_term('smith'.dup)

      expect(results.to_a).to eq([enrollment])
    end

    context 'when searching lists by a client ID' do
      let!(:project) { create(:hmis_hud_project, data_source: ds1) }
      let(:match) { holder('AB123') }
      let(:other) { client_named('Zzother') }

      it 'finds the enrollment of the client holding the ID' do
        enrollment = create(:hmis_hud_enrollment, data_source: ds1, project: project, client: match)
        create(:hmis_hud_enrollment, data_source: ds1, project: project, client: other)

        results = Hmis::Hud::Enrollment.where(project_pk: project.id).matching_search_term('AB123'.dup)

        expect(results.to_a).to eq([enrollment])
      end

      it 'finds the household of the client holding the ID' do
        enrollment = create(:hmis_hud_enrollment, data_source: ds1, project: project, client: match)
        create(:hmis_hud_enrollment, data_source: ds1, project: project, client: other)

        results = Hmis::Hud::Household.where(data_source_id: ds1.id).client_matches_search_term('AB123')

        expect(results.map(&:household_id)).to eq([enrollment.household_id])
      end

      it 'finds the CE referral of the client holding the ID' do
        referral = create(:hmis_ce_referral, data_source: ds1, client: match)
        create(:hmis_ce_referral, data_source: ds1, client: other)

        expect(Hmis::Ce::Referral.matching_search_term('AB123').to_a).to eq([referral])
      end
    end

    context 'when MCI is enabled' do
      it 'keeps an MCI ID out of the lookup SQL text' do
        match = client_named('Zzmci')
        create(:mci_external_id, source: match, value: '55501')
        statements = []
        collect = ->(*, payload) { statements << payload[:sql] }

        results = ActiveSupport::Notifications.subscribed(collect, 'sql.active_record') { search('55501') }

        expect(results).to eq([match])
        expect(statements.grep(/"external_ids".*55501/)).to eq([])
      end

      it 'finds a client by MCI ID and by MCI Unique ID' do
        mci_client = client_named('Zzmci')
        unique_client = client_named('Zzunique')
        create(:mci_external_id, source: mci_client, value: '55501')
        create(:mci_unique_id_external_id, source: unique_client, value: '55502')

        expect(search('55501')).to eq([mci_client])
        expect(search('55502')).to eq([unique_client])
      end

      it 'does not find a non-numeric MCI value' do
        create(:mci_external_id, source: client_named('Zzmci'), value: 'ABC123')

        expect(search('ABC123')).to eq([])
      end
    end

    it 'does not find an MCI ID when MCI is disabled' do
      record = create(:mci_external_id, source: client_named('Zzmci'), value: '55501')
      record.remote_credential.update!(active: false)

      expect(search('55501')).to eq([])
    end
  end
end
