###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'

RSpec.describe ClientSearch do
  let!(:target_client) { create(:authoritative_hud_client, FirstName: 'Zzexclude', LastName: 'Zztarget', SSN: '999887777', DOB: Date.new(1980, 5, 5)) }
  let!(:other_client) { create(:authoritative_hud_client, FirstName: 'Zzopen', LastName: 'Zzother', SSN: '111223333', DOB: Date.new(1981, 6, 6)) }

  def excluding(client)
    GrdaWarehouse::Hud::Client.arel_table[:id].not_eq(client.id)
  end

  describe '.text_searcher' do
    it 'applies the filter to an SSN match' do
      results = GrdaWarehouse::Hud::Client.searchable.text_searcher('999-88-7777', sorted: false, name_and_ssn_filter: excluding(target_client))

      expect(results.to_a).to eq([])
    end

    it 'keeps an SSN match the filter allows' do
      results = GrdaWarehouse::Hud::Client.searchable.text_searcher('999-88-7777', sorted: false, name_and_ssn_filter: excluding(other_client))

      expect(results.to_a).to eq([target_client])
    end

    it 'applies the filter to a name match' do
      results = GrdaWarehouse::Hud::Client.searchable.text_searcher('Zzexclude Zztarget', sorted: false, name_and_ssn_filter: excluding(target_client))

      expect(results.to_a).to eq([])
    end

    it 'ignores the filter for a DOB match' do
      results = GrdaWarehouse::Hud::Client.searchable.text_searcher('05/05/1980', sorted: false, name_and_ssn_filter: excluding(target_client))

      expect(results.to_a).to eq([target_client])
    end

    it 'filters nothing when the parameter is omitted' do
      results = GrdaWarehouse::Hud::Client.searchable.text_searcher('999-88-7777', sorted: false)

      expect(results.to_a).to eq([target_client])
    end
  end

  describe '.text_searcher with numeric Scan Card codes' do
    before { allow(HmisEnforcement).to receive(:hmis_enabled?).and_return(true) }

    let!(:id_client) { create(:hmis_hud_client, personal_id: SecureRandom.hex) }
    let!(:personal_id_client) { create(:hmis_hud_client, personal_id: '987654321') }
    let!(:card_client) { create(:hmis_hud_client, personal_id: SecureRandom.hex) }

    def search(text)
      Hmis::Hud::Client.text_searcher(text, sorted: false)
    end

    it 'returns both clients when a scan card code matches a client id' do
      create(:hmis_scan_card_code, client: card_client, value: id_client.id.to_s)

      expect(search(id_client.id.to_s)).to contain_exactly(id_client, card_client)
    end

    it 'returns both clients when a scan card code matches a personal id' do
      create(:hmis_scan_card_code, client: card_client, value: '987654321')

      expect(search('987654321')).to contain_exactly(personal_id_client, card_client)
    end

    it 'returns the scan card client when nothing else matches' do
      create(:hmis_scan_card_code, client: card_client, value: '9999999999')

      expect(search('9999999999')).to contain_exactly(card_client)
    end

    it 'matches a scan card code with leading zeros only on the exact value' do
      create(:hmis_scan_card_code, client: card_client, value: '00123456789')

      expect(search('00123456789')).to contain_exactly(card_client)
      expect(search('123456789')).to eq([])
    end

    it 'ignores an expired scan card code' do
      create(:hmis_scan_card_code, client: card_client, value: id_client.id.to_s, expires_at: Date.current - 2.days)

      expect(search(id_client.id.to_s)).to contain_exactly(id_client)
    end

    it 'returns both clients when a scan card code matches a merged client id' do
      deleted_client = create(:hmis_hud_client)
      Hmis::ClientMergeHistory.create!(retained_client: id_client, deleted_client: deleted_client, client_merge_audit: create(:hmis_client_merge_audit, actor: create(:hmis_user)))
      deleted_client.destroy!
      create(:hmis_scan_card_code, client: card_client, value: deleted_client.id.to_s)

      expect(search(deleted_client.id.to_s)).to contain_exactly(id_client, card_client)
    end

    it 'returns both clients when a scan card code matches a warehouse destination id' do
      warehouse_client = create(:hmis_warehouse_client, source: id_client, data_source: id_client.data_source)
      create(:hmis_scan_card_code, client: card_client, value: warehouse_client.destination_id.to_s)

      expect(search(warehouse_client.destination_id.to_s)).to include(id_client, card_client)
    end

    it 'returns only the scan card client for a dashed code' do
      create(:hmis_scan_card_code, client: card_client, value: "#{id_client.id}-99")

      expect(search("#{id_client.id}-99")).to contain_exactly(card_client)
    end

    it 'returns both clients through GrdaWarehouse::Hud::Client as a join query' do
      create(:hmis_scan_card_code, client: card_client, value: id_client.id.to_s)

      results = GrdaWarehouse::Hud::Client.text_searcher(id_client.id.to_s, sorted: false, resolve_for_join_query: true)

      expect(results.map { |row| row['client_id'] }).to contain_exactly(id_client.id, card_client.id)
    end

    it 'ignores scan card codes when HMIS is disabled' do
      allow(HmisEnforcement).to receive(:hmis_enabled?).and_return(false)
      create(:hmis_scan_card_code, client: card_client, value: id_client.id.to_s)

      expect(search(id_client.id.to_s)).to contain_exactly(id_client)
    end
  end

  describe '.text_searcher when a scan card code is also an external ID' do
    before { allow(HmisEnforcement).to receive(:hmis_enabled?).and_return(true) }

    let!(:card_client) { create(:hmis_hud_client) }
    let!(:holder) { create(:hmis_hud_client, data_source: card_client.data_source) }
    let!(:scan_card) { create(:hmis_scan_card_code, client: card_client, value: 'AB123') }

    before do
      create(:external_id_type, data_source: holder.data_source, namespace: 'legacy_a')
      create(:legacy_external_id, source: holder, value: 'AB123')
    end

    it 'returns the scan card client and the external ID holder' do
      results = Hmis::Hud::Client.text_searcher('AB123', sorted: false)

      expect(results).to contain_exactly(card_client, holder)
    end

    it 'returns only the external ID holder when the scan card client is outside the scope' do
      results = Hmis::Hud::Client.where(id: holder.id).text_searcher('AB123', sorted: false)

      expect(results).to contain_exactly(holder)
    end

    it 'leaves out a client holding the code as an MCI ID' do
      mci_client = create(:hmis_hud_client, data_source: card_client.data_source)
      create(:mci_external_id, source: mci_client, value: 'AB123')
      expect(HmisExternalApis::AcHmis::Mci.enabled?).to eq(true)

      results = Hmis::Hud::Client.text_searcher('AB123', sorted: false)

      expect(results).to contain_exactly(card_client, holder)
    end
  end

  describe 'warehouse text search with a generated Scan Card code' do
    before { allow(HmisEnforcement).to receive(:hmis_enabled?).and_return(true) }

    it 'returns only the destination client of the card holder' do
      card_link, = create_list(:hmis_warehouse_client, 2)
      code = Hmis::ScanCardCode.generate_code
      create(:hmis_scan_card_code, client: card_link.source, value: code)

      results = GrdaWarehouse::Hud::Client.text_search(code)

      expect(results.pluck(:id)).to eq([card_link.destination_id])
    end
  end

  describe '.text_searcher with numeric record IDs' do
    before { allow(HmisEnforcement).to receive(:hmis_enabled?).and_return(true) }

    let!(:id_client) { create(:hmis_hud_client, personal_id: SecureRandom.hex) }
    let!(:holder) { create(:hmis_hud_client, personal_id: SecureRandom.hex, data_source: id_client.data_source) }
    let(:merged_client) { create(:hmis_hud_client, personal_id: SecureRandom.hex) }
    let(:destination_id) { create(:hmis_warehouse_client, source: id_client, data_source: id_client.data_source).destination_id }

    before do
      Hmis::ClientMergeHistory.create!(retained_client: id_client, deleted_client: merged_client, client_merge_audit: create(:hmis_client_merge_audit, actor: create(:hmis_user)))
      merged_client.destroy!
    end

    def search(text)
      Hmis::Hud::Client.text_searcher(text, sorted: false)
    end

    it 'finds a client by its own, merged or destination ID' do
      expect(search(id_client.id.to_s)).to contain_exactly(id_client)
      expect(search(merged_client.id.to_s)).to contain_exactly(id_client)
      expect(search(destination_id.to_s)).to include(id_client)
    end

    { 'with a leading zero' => '0%d', 'followed by a dash and digits' => '%d-12' }.each do |description, template|
      it "does not find a client by a record ID #{description}" do
        [id_client.id, merged_client.id, destination_id].each do |id|
          expect(search(format(template, id))).to eq([])
        end
      end
    end

    it 'finds only the holder of a PersonalID with a leading zero' do
      holder.update!(personal_id: "0#{id_client.id}")

      expect(search("0#{id_client.id}")).to contain_exactly(holder)
    end

    it 'finds only the holder of a scan card code with a leading zero' do
      create(:hmis_scan_card_code, client: holder, value: "0#{id_client.id}")

      expect(search("0#{id_client.id}")).to contain_exactly(holder)
    end

    it 'finds only the holder of a configured external ID with a leading zero' do
      create(:external_id_type, data_source: holder.data_source, namespace: 'legacy_a')
      create(:legacy_external_id, source: holder, value: "0#{id_client.id}")

      expect(search("0#{id_client.id}")).to contain_exactly(holder)
    end
  end

  describe '.text_searcher with a 32-character PersonalID' do
    { 'hex' => '0A1B2C3D4E5F60718293A4B5C6D7E8F9', 'all digits' => '01234567890123456789012345678901' }.each do |description, personal_id|
      it "finds the client by the plain and dashed forms (#{description})" do
        target_client.data_source.update!(munged_personal_id: true)
        target_client.update!(PersonalID: personal_id)
        dashed = target_client.uuid

        expect(dashed).to match(/\A\w{8}-\w{4}-\w{4}-\w{4}-\w{12}\z/)
        [personal_id, personal_id.downcase, dashed].each do |term|
          expect(GrdaWarehouse::Hud::Client.searchable.text_searcher(term, sorted: false)).to contain_exactly(target_client)
        end
      end
    end
  end
end
