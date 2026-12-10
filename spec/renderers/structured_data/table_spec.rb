###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'

RSpec.describe StructuredData::Table do
  def table(value, labels: nil)
    spec = labels ? StructuredData::ColumnSpec.new(labels: labels) : StructuredData::ColumnSpec::NONE
    described_class.new(value, spec: spec)
  end

  describe '#rows' do
    it 'turns each inner array of an array of arrays of hashes into rows numbered by group' do
      value = [[{ id: 2, project: 'A' }, { id: 3, project: 'B' }], [{ id: 4 }]]

      expect(table(value).rows).to eq(
        [
          { 'group' => 1, 'id' => 2, 'project' => 'A' },
          { 'group' => 1, 'id' => 3, 'project' => 'B' },
          { 'group' => 2, 'id' => 4 },
        ],
      )
    end

    it 'treats an array of hashes as one row per hash, with no group' do
      expect(table([{ a: 1 }, { 'a' => 2 }]).rows).to eq([{ 'a' => 1 }, { 'a' => 2 }])
    end

    it 'treats a single hash as one row' do
      expect(table({ a: 1 }).rows).to eq([{ 'a' => 1 }])
    end

    it 'returns no rows for an empty array' do
      expect(table([]).rows).to eq([])
    end

    [
      [[1, 2]],
      [{ a: 1 }, 2],
      [[{ a: 1 }, 2]],
      [{ a: { b: 1 } }],
      [{ a: [1] }],
    ].each do |value|
      it "cannot flatten #{value.inspect}" do
        expect(table(value).rows).to be_nil
      end
    end
  end

  describe '#tabular?' do
    it 'is true for flattenable values, including an empty array, and false otherwise' do
      expect(table([[{ a: 1 }]]).tabular?).to be(true)
      expect(table([]).tabular?).to be(true)
      expect(table([[1, 2]]).tabular?).to be(false)
    end
  end

  describe '#record?' do
    it 'is a record only for a hash' do
      expect([table({ a: 1 }).record?, table([{ a: 1 }]).record?]).to eq([true, false])
    end
  end

  describe '#columns' do
    let(:rows_value) { [[{ id: 2, project: 'A' }, { id: 3, project: 'B' }]] }

    it 'puts group first, then the named columns, then the rest, skipping named columns no row has' do
      columns = table(rows_value, labels: { 'project' => 'Project', 'personal_id' => 'HMIS Personal ID' }).columns

      expect(columns.keys).to eq(['group', 'project', 'id'])
      expect(columns).to include('group' => 'Group', 'project' => 'Project', 'id' => 'Id')
    end

    it 'relabels group when asked' do
      expect(table(rows_value, labels: { 'group' => 'Overlap' }).columns['group']).to eq('Overlap')
    end

    it 'orders unnamed keys by first appearance' do
      expect(table([{ b: 1 }, { a: 1, b: 2 }]).columns.keys).to eq(['b', 'a'])
    end

    it 'is empty when the value is not tabular' do
      expect(table([[1, 2]]).columns).to eq({})
    end
  end
end
