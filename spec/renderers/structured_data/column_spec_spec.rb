###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'

RSpec.describe StructuredData::ColumnSpec do
  it 'normalizes keys to strings and answers text and date membership' do
    spec = described_class.new(labels: { id: 'ID' }, text_columns: [:id], date_columns: ['entry_date'])

    expect(spec.labels).to eq('id' => 'ID')
    expect([spec.text?('id'), spec.text?(:entry_date), spec.date?(:entry_date), spec.date?('id')]).to eq([true, false, true, false])
  end

  it 'has an empty spec that describes nothing' do
    expect(described_class::NONE).to eq(described_class.new)
    expect(described_class::NONE.labels).to eq({})
  end

  describe '#described?' do
    it 'is false for NONE' do
      expect(described_class::NONE.described?).to be(false)
    end

    it 'is true when only labels are set' do
      expect(described_class.new(labels: { 'a' => 'A' }).described?).to be(true)
    end

    it 'is true when only text_columns are set' do
      expect(described_class.new(text_columns: ['a']).described?).to be(true)
    end

    it 'is true when only date_columns are set' do
      expect(described_class.new(date_columns: ['d']).described?).to be(true)
    end
  end
end
