###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'

RSpec.describe HmisExternalApis::ClientExternalIdConfiguration, type: :model do
  let!(:ds1) { create :hmis_data_source }
  let!(:ds2) { create :hmis_data_source }

  def configure(value)
    AppConfigProperty.create!(key: described_class::KEY, value: value)
  end

  def configure_invalid(value)
    AppConfigProperty.new(key: described_class::KEY, value: value).save!(validate: false)
  end

  def entry(**attrs)
    { 'data_source_id' => ds1.id, 'namespace' => 'legacy_a', 'label' => 'Legacy ID (A)' }.merge(attrs.stringify_keys)
  end

  describe '#types' do
    it 'is empty when the key is unset' do
      expect(described_class.new.types).to eq([])
    end

    it 'returns each configured field in configured order' do
      configure([entry(url_template: 'https://example.com/c/{value}'), entry(data_source_id: ds2.id, namespace: 'legacy_b', label: 'Legacy ID (B)')])

      expect(described_class.new.types.map(&:to_h)).to eq(
        [
          { data_source_id: ds1.id, namespace: 'legacy_a', label: 'Legacy ID (A)', url_template: 'https://example.com/c/{value}' },
          { data_source_id: ds2.id, namespace: 'legacy_b', label: 'Legacy ID (B)', url_template: nil },
        ],
      )
    end
  end

  describe 'data source filtering' do
    before do
      configure(
        [
          entry,
          entry(data_source_id: ds2.id, namespace: 'legacy_c', label: 'Legacy ID (C)'),
          entry(namespace: 'legacy_b', label: 'Legacy ID (B)'),
        ],
      )
    end

    it 'returns only the types of the given data source, in configured order' do
      expect(described_class.new.types_for(ds1.id).map(&:namespace)).to eq(['legacy_a', 'legacy_b'])
    end

    it 'lists every configured namespace in configured order' do
      expect(described_class.new.namespaces).to eq(['legacy_a', 'legacy_c', 'legacy_b'])
    end
  end

  it 'keeps the types of the other data sources when a configured data source is deleted' do
    configure([entry, entry(data_source_id: ds2.id, namespace: 'legacy_b', label: 'Legacy ID (B)')])
    ds2.destroy!

    expect(described_class.new.types_for(ds1.id).map(&:namespace)).to eq(['legacy_a'])
  end

  describe 'IdType#url_for' do
    it 'escapes the value into the template' do
      configure([entry(url_template: 'https://example.com/c/{value}')])

      expect(described_class.new.types.first.url_for('A/1 2')).to eq('https://example.com/c/A%2F1%202')
    end

    it 'accepts the placeholder in the query' do
      configure([entry(url_template: 'https://example.com/c?id={value}')])

      expect(described_class.new.types.first.url_for('a&b=c')).to eq('https://example.com/c?id=a%26b%3Dc')
    end

    it 'is nil without a template' do
      configure([entry])

      expect(described_class.new.types.first.url_for('48481')).to be_nil
    end
  end

  describe 'misconfiguration' do
    def expect_misconfiguration(value, problem, without: nil)
      configure_invalid(value)

      expect { described_class.new.types }.to raise_error(described_class::Misconfiguration) do |error|
        expect(error.message).to include(described_class::KEY)
        expect(error.message).to match(problem)
        expect(error.message).not_to include(without) if without
      end
    end

    it 'rejects a value that is not a list' do
      expect_misconfiguration({ 'namespace' => 'legacy_a' }, /must be a list/)
    end

    it 'rejects an entry that is not an object' do
      expect_misconfiguration(['legacy_a'], /must be an object/)
    end

    it 'rejects a misspelled optional field without naming it' do
      expect_misconfiguration([entry, entry(namespace: 'legacy_b', label: 'Legacy ID (B)', url_templte: 'https://example.com/c/{value}')], /entry 1 has an unknown field/, without: 'url_templte')
    end

    it 'rejects a data_source_id given as a string' do
      expect_misconfiguration([entry(data_source_id: ds1.id.to_s)], /data_source_id/)
    end

    it 'rejects the ID of a data source that is not HMIS' do
      warehouse_ds = create(:hmis_data_source, hmis: nil)

      expect_misconfiguration([entry(data_source_id: warehouse_ds.id)], /data_source_id/)
    end

    ['data_source_id', 'namespace', 'label'].each do |field|
      it "rejects an entry without #{field}" do
        expect_misconfiguration([entry.except(field)], /#{field}/)
      end
    end

    ['namespace', 'label'].each do |field|
      it "rejects a blank #{field}" do
        expect_misconfiguration([entry(field => ' ')], /#{field} must be a non-blank string/)
      end
    end

    it 'rejects a namespace repeated within a data source' do
      expect_misconfiguration([entry, entry(label: 'Other')], /duplicate namespace/, without: 'legacy_a')
    end

    it 'rejects a namespace repeated across data sources' do
      expect_misconfiguration([entry, entry(data_source_id: ds2.id)], /duplicate namespace/)
    end

    it 'rejects a label repeated within a data source, ignoring case and extra spaces' do
      expect_misconfiguration([entry, entry(namespace: 'legacy_b', label: ' legacy  id (a) ')], /duplicate label/)
    end

    it 'accepts the same label in different data sources' do
      configure([entry, entry(data_source_id: ds2.id, namespace: 'legacy_b')])

      expect(described_class.new.types.map(&:label)).to eq(['Legacy ID (A)', 'Legacy ID (A)'])
    end

    it 'rejects a url_template that is not a string' do
      expect_misconfiguration([entry(url_template: 5)], /url_template/)
    end

    [
      HmisExternalApis::AcHmis::Mci::SYSTEM_ID,
      HmisExternalApis::AcHmis::WarehouseChangesJob::NAMESPACE,
      HmisExternalApis::AcHmis::Mper::SYSTEM_ID,
    ].each do |namespace|
      it "rejects the reserved namespace #{namespace}" do
        expect_misconfiguration([entry(namespace: namespace)], /reserved namespace/)
      end
    end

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
    }.each do |description, template|
      it "rejects a url_template with #{description}" do
        expect_misconfiguration([entry(url_template: template)], /url_template/)
      end
    end

    it 'leaves the configured value out of the message' do
      configure_invalid([entry(url_template: 'https://good.org@other.org/{value}')])

      expect { described_class.new.types }.to raise_error(described_class::Misconfiguration) do |error|
        expect(error.message).not_to include('other.org')
      end
    end
  end
end
