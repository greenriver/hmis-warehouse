###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'

RSpec.describe HmisExternalApis::ExternalIdType, type: :model do
  let!(:ds1) { create :hmis_data_source }
  let!(:ds2) { create :hmis_data_source }

  def build_type(**attrs)
    build(:external_id_type, data_source: ds1, **attrs)
  end

  def create_type(**attrs)
    create(:external_id_type, data_source: ds1, **attrs)
  end

  def errors_on(attribute, record)
    record.validate
    record.errors[attribute]
  end

  describe '#url_for' do
    it 'escapes the value into the template' do
      type = create_type(url_template: 'https://example.com/c/{value}')

      expect(type.url_for('A/1 2')).to eq('https://example.com/c/A%2F1%202')
    end

    it 'accepts the placeholder in the query' do
      type = create_type(url_template: 'https://example.com/c?id={value}')

      expect(type.url_for('a&b=c')).to eq('https://example.com/c?id=a%26b%3Dc')
    end

    it 'is nil without a template' do
      expect(create_type.url_for('48481')).to be_nil
    end

    it 'is nil for a stored template that skipped validation' do
      type = create_type(url_template: 'https://example.com/c/{value}')
      type.update_column(:url_template, 'javascript:alert({value})')

      expect(described_class.find(type.id).url_for('48481')).to be_nil
    end
  end

  describe 'url_template validation' do
    {
      'an http URL' => 'http://example.com/{value}',
      'a javascript URL' => 'javascript:alert({value})',
      'no placeholder' => 'https://example.com/c',
      'the placeholder in the host' => 'https://{value}.example.com/',
      'the placeholder in the host and the path' => 'https://{value}.example.com/{value}',
      "the parser's stand-in text in the path" => 'https://{value}.example.com/external-id-value',
      'the placeholder in the fragment' => "https://example.com/c\#{value}",
      'user info' => 'https://good.org@other.org/{value}',
      'no host' => 'https:///x/{value}',
      'a second line' => "javascript:alert(1)//{value}\nhttps://example.com/{value}",
      'an empty string' => '',
    }.each do |description, template|
      it "rejects #{description}" do
        expect(errors_on(:url_template, build_type(url_template: template))).to contain_exactly(/must be an https URL/)
      end
    end

    it 'rejects an invalid template on an existing type' do
      type = create_type(url_template: 'https://example.com/{value}')

      expect(type.update(url_template: 'http://example.com/{value}')).to eq(false)
      expect(type.errors[:url_template]).to contain_exactly(/must be an https URL/)
    end

    it 'leaves the rejected value out of the message' do
      type = build_type(url_template: 'https://good.org@other.org/{value}')
      type.validate

      expect(type.errors.full_messages.join).not_to include('other.org')
    end
  end

  describe 'namespace validation' do
    it 'rejects a blank namespace' do
      expect(errors_on(:namespace, build_type(namespace: ' '))).to include("can't be blank")
    end

    it 'rejects surrounding spaces' do
      expect(errors_on(:namespace, build_type(namespace: 'legacy_a '))).to contain_exactly('must not start or end with a space')
    end

    [
      HmisExternalApis::AcHmis::Mci::SYSTEM_ID,
      HmisExternalApis::AcHmis::WarehouseChangesJob::NAMESPACE,
      HmisExternalApis::AcHmis::Mper::SYSTEM_ID,
    ].each do |namespace|
      it "rejects the reserved namespace #{namespace}" do
        expect(errors_on(:namespace, build_type(namespace: namespace))).to contain_exactly('is reserved')
      end
    end

    it 'rejects a namespace used by another data source' do
      create_type(namespace: 'legacy_a')

      expect(errors_on(:namespace, build_type(data_source: ds2, namespace: 'legacy_a'))).to contain_exactly('has already been taken')
    end
  end

  describe 'label validation' do
    before { create_type(namespace: 'legacy_a', label: 'Legacy ID (A)') }

    it 'rejects a blank label' do
      expect(errors_on(:label, build_type(namespace: 'legacy_b', label: ' '))).to contain_exactly("can't be blank")
    end

    it 'rejects a label repeated within a data source, ignoring case and extra spaces' do
      expect(errors_on(:label, build_type(namespace: 'legacy_b', label: ' legacy  id (a) '))).to contain_exactly('has already been taken')
    end

    it 'accepts the same label in another data source' do
      expect(build_type(data_source: ds2, namespace: 'legacy_b', label: 'Legacy ID (A)')).to be_valid
    end
  end

  describe 'data source validation' do
    it 'rejects a new type for a data source that is not HMIS' do
      warehouse_ds = create(:hmis_data_source, hmis: nil)

      expect(errors_on(:data_source, build_type(data_source: warehouse_ds))).to contain_exactly('must be an HMIS data source')
    end

    it 'saves a label edit after the data source is deleted' do
      type = create_type
      ds1.destroy!

      expect(described_class.find(type.id).update(label: 'Renamed')).to eq(true)
      expect(described_class.find(type.id).label).to eq('Renamed')
    end
  end

  describe 'fields that cannot change' do
    let!(:type) { create_type(namespace: 'legacy_a') }

    it 'raises on a namespace change' do
      expect { type.update(namespace: 'legacy_b') }.to raise_error(ActiveRecord::ReadonlyAttributeError)
    end

    it 'raises on a data source change' do
      expect { type.update(data_source_id: ds2.id) }.to raise_error(ActiveRecord::ReadonlyAttributeError)
    end
  end

  describe 'destroy' do
    let!(:type) { create_type(namespace: 'legacy_a') }

    it 'is blocked while IDs exist in the namespace' do
      create(:legacy_external_id, source: create(:hmis_hud_client, data_source: ds1))

      expect(type.destroy).to eq(false)
      expect(described_class.exists?(type.id)).to eq(true)
    end

    it 'deletes a type whose namespace holds no IDs' do
      create(:legacy_external_id, namespace: 'legacy_b', source: create(:hmis_hud_client, data_source: ds1))

      expect { type.destroy }.to change(described_class, :count).by(-1)
    end
  end

  describe 'change history' do
    before { PaperTrail.enabled = true }
    after { PaperTrail.enabled = false }

    it 'keeps the previous link template' do
      type = create_type(url_template: 'https://example.com/old/{value}')

      type.update!(url_template: 'https://example.com/new/{value}')

      version = type.versions.where(event: 'update').sole
      expect(version.changeset['url_template']).to eq(['https://example.com/old/{value}', 'https://example.com/new/{value}'])
    end
  end
end
