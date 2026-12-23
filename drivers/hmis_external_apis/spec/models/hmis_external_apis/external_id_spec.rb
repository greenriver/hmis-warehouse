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
end
