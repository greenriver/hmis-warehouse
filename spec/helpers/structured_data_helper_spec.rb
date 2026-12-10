###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'

RSpec.describe StructuredDataHelper, type: :helper do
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
