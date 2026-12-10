###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'

RSpec.describe StructuredData::XlsxDetailSheet do
  let(:spec) do
    StructuredData::ColumnSpec.new(
      labels: { 'id' => 'ID', 'entry_date' => 'Entry Date' },
      text_columns: ['id'],
      date_columns: ['entry_date'],
    )
  end
  let(:package) { Axlsx::Package.new }

  def build_sheet(entries)
    described_class.new(workbook: package.workbook, name: 'Details', reference_title: 'Client', spec: spec).add(entries)
    Roo::Excelx.new(StringIO.new(package.to_stream.read), extension: :xlsx).sheet('Details')
  end

  def entry(reference: 7, **row)
    { reference: reference, row: row.transform_keys(&:to_s) }
  end

  it 'writes the reference title then the labelled columns as the header' do
    sheet = build_sheet([entry(id: '1', entry_date: '2025-11-01')])

    expect(sheet.row(1)).to eq(['Client', 'ID', 'Entry Date'])
  end

  it 'keeps leading zeros in text columns' do
    sheet = build_sheet([entry(id: '00123', entry_date: '2025-11-01')])

    expect(sheet.cell(2, 2)).to eq('00123')
    expect(sheet.celltype(2, 2)).to eq(:string)
  end

  it 'writes ISO dates as dates' do
    sheet = build_sheet([entry(id: '1', entry_date: '2025-11-01')])

    expect(sheet.celltype(2, 3)).to eq(:date)
    expect(sheet.cell(2, 3)).to eq(Date.new(2025, 11, 1))
  end

  it 'writes a date-column value that is not a real ISO date unchanged' do
    sheet = build_sheet(['2026-02-30', 'unknown', nil].map { |value| entry(id: '1', entry_date: value) })

    expect((2..4).map { |row| sheet.cell(row, 3) }).to eq(['2026-02-30', 'unknown', nil])
    expect((2..4).map { |row| sheet.celltype(row, 3) }).not_to include(:date)
  end

  it 'adds no sheet for no entries' do
    result = described_class.new(workbook: package.workbook, name: 'Details', reference_title: 'Client', spec: spec).add([])

    expect(result).to be_nil
    expect(package.workbook.worksheets).to be_empty
  end
end
