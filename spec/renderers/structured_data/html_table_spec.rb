###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'

RSpec.describe StructuredData::HtmlTable do
  def render(value, labels: nil)
    spec = labels ? StructuredData::ColumnSpec.new(labels: labels) : StructuredData::ColumnSpec::NONE
    described_class.render(value, spec: spec)
  end

  it 'escapes cell text and emits no script tag' do
    html = render([{ project: '<script>x</script>' }])

    expect(Capybara.string(html)).to have_css('td', text: '<script>x</script>', exact_text: true)
    expect(html).not_to include('<script')
  end

  it 'escapes html-safe cell values' do
    html = render([{ 'a' => '<script>x</script>'.html_safe }])

    expect(html).to include('&lt;script&gt;')
    expect(html).not_to include('<script>')
  end

  it 'puts the header row in tbody so sticky thead styling does not apply' do
    html = render([{ a: 1 }])

    expect(html).not_to include('<thead')
    expect(Capybara.string(html)).to have_css('table.table.table-sm.table-bordered.mb-0 tbody tr:first-child th', text: 'A')
  end

  it 'wraps the table in a scroll container so a wide table stays inside its cell' do
    expect(Capybara.string(render([{ a: 1 }]))).to have_css('div.overflow-auto > table', count: 1)
    expect(Capybara.string(render({ a: 1 }))).to have_css('div.overflow-auto > table', count: 1)
  end

  it 'keeps every header title on one line' do
    page = Capybara.string(render([{ a: 1, b: 2 }], labels: { 'a' => 'A long column title' }))

    expect(page).to have_css('th.text-nowrap', count: 2)
    expect(page).not_to have_css('th:not(.text-nowrap)')
    expect(page).not_to have_css('td.text-nowrap')
  end

  it 'renders one body row per flattened row, with nil as an empty cell' do
    html = render([{ a: 1, b: nil }, { a: 2, b: 'x' }])
    cells = Capybara.string(html).all('tbody tr:not(:first-child)').map { |tr| tr.all('td').map(&:text) }

    expect(cells).to eq([['1', ''], ['2', 'x']])
  end

  it 'writes each group number once, in a cell spanning the rows of its group' do
    html = render([[{ id: 1 }, { id: 2 }, { id: 3 }], [{ id: 4 }]])
    rows = Capybara.string(html).all('tbody tr:not(:first-child)')

    expect(rows.map { |tr| tr.all('td').map(&:text) }).to eq([['1', '1'], ['2'], ['3'], ['2', '4']])
    expect(rows.map { |tr| tr.all('td[rowspan]').map { |td| [td.text, td[:rowspan]] } }).to eq([[['1', '3']], [], [], [['2', '1']]])
    expect(Capybara.string(html)).to have_css('td.align-middle[rowspan]', count: 2)
  end

  it 'renders a hash as one row per key, with the label beside its value' do
    html = render({ ga: 1, earned_amount: nil, snap: true }, labels: { 'ga' => 'General Assistance' })
    rows = Capybara.string(html).all('tbody tr').map { |tr| [tr.find('th').text, tr.find('td').text] }

    expect(rows).to eq([['General Assistance', '1'], ['Earned amount', ''], ['Snap', ' Yes']])
    page = Capybara.string(html)
    expect(page).to have_css('th.c-table__field-label[scope="row"]:not(.text-nowrap)', count: 3)
    expect(page).to have_css('td.text-nowrap', count: 3)
  end

  it 'keeps a one-row array of hashes as a header row over a value row' do
    html = render([{ a: 1, b: 2 }])
    rows = Capybara.string(html).all('tbody tr').map { |tr| [tr.all('th').map(&:text), tr.all('td').map(&:text)] }

    expect(rows).to eq([[['A', 'B'], []], [[], ['1', '2']]])
  end

  it 'renders booleans with the app yes_no icon and text' do
    html = described_class.render([{ a: true, b: false }])

    # Literal markup, so drift between this and the view's yes_no fails here.
    expect(Capybara.string(html).all('td').map { |td| td.native.inner_html }).to eq(
      [
        '<span class="icon-checkmark o-color--positive"></span> Yes',
        '<span class="icon-cross o-color--danger"></span> No',
      ],
    )
  end

  it 'falls back to pretty JSON in a pre for values that cannot be flattened' do
    html = render([[1, 2]])

    expect(Capybara.string(html).find('pre').text).to eq(JSON.pretty_generate([[1, 2]]))
    expect(html).not_to include('<table')
  end

  it 'renders a hash holding a nested value as JSON, not a label/value table' do
    value = { 'members' => [{ 'age' => 5 }] }
    page = Capybara.string(described_class.render(value))

    expect(page).not_to have_css('table')
    expect(JSON.parse(page.find('pre').text)).to eq(value)
  end

  it 'renders nothing for an empty hash or array, with no scroll container' do
    expect([described_class.render({}), described_class.render([])]).to eq(['', ''])
  end

  it 'renders nothing for rows that have no columns' do
    expect(render([{}])).to eq('')
  end

  it 'leaves a missing key blank in its own column within a spanned group' do
    html = described_class.render([[{ a: 1, b: 2 }, { a: 3 }]])
    rows = Capybara.string(html).all('tbody tr').drop(1).map { |tr| tr.all('td').map(&:text) }

    expect(rows).to eq([['1', '1', '2'], ['3', '']])
  end

  it 'escapes a spec label in both layouts' do
    spec = StructuredData::ColumnSpec.new(labels: { 'a' => '<b>A</b>' })

    [described_class.render([{ a: 1 }], spec: spec), described_class.render({ a: 1 }, spec: spec)].each do |html|
      expect(html).to include('&lt;b&gt;A&lt;/b&gt;')
      expect(html).not_to include('<b>')
    end
  end

  it 'escapes values in the JSON fallback' do
    html = described_class.render({ 'a' => [{ 'b' => '<script>x</script>' }] })

    expect(html).to include('&lt;script&gt;')
    expect(html).not_to include('<script>')
  end

  it 'escapes a value in the label/value layout' do
    html = described_class.render({ a: '<script>x</script>' })

    expect(html).to include('&lt;script&gt;x&lt;/script&gt;')
    expect(html).not_to include('<script>')
  end
end
