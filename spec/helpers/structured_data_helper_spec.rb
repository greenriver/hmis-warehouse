###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'

RSpec.describe StructuredDataHelper, type: :helper do
  let(:value) { [[{ id: 2, project: 'A' }], [{ id: 3 }]] }

  it 'delegates row flattening to StructuredDataTable' do
    expect(helper.structured_data_rows(value)).to eq(StructuredDataTable.new(value).rows)
    expect(helper.structured_data_rows([[1, 2]])).to be_nil
  end

  it 'delegates column ordering and labelling' do
    rows = helper.structured_data_rows(value)

    expect(helper.structured_data_columns(rows, columns: { 'project' => 'Project' })).to eq(
      'group' => 'Group', 'project' => 'Project', 'id' => 'Id',
    )
  end

  it 'returns nil for a scalar cell so the caller formats it' do
    expect([helper.structured_data_cell(5), helper.structured_data_cell('x')]).to eq([nil, nil])
  end

  it 'renders an array or hash cell as a table with spec labels' do
    spec = StructuredData::ColumnSpec.new(labels: { 'a' => 'A!' })
    html = helper.structured_data_cell([{ a: 1 }], spec: spec)

    expect(Capybara.string(html).all('th').map(&:text)).to eq(['A!'])
  end

  it 'renders booleans through yes_no' do
    html = helper.structured_data_cell([{ a: true }])

    expect(Capybara.string(html).find('td').native.inner_html).to eq(helper.yes_no(true))
  end

  it 'renders pretty JSON for values that cannot be flattened and nothing for an empty array' do
    expect(Capybara.string(helper.structured_data_cell([[1, 2]])).find('pre').text).to eq(JSON.pretty_generate([[1, 2]]))
    expect(helper.structured_data_cell([])).to eq('')
  end
end
