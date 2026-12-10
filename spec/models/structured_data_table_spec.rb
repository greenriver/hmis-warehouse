###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'

RSpec.describe StructuredDataTable do
  def table(value, **options)
    described_class.new(value, **options)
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

  describe '#columns' do
    let(:rows_value) { [[{ id: 2, project: 'A' }, { id: 3, project: 'B' }]] }

    it 'puts group first, then the named columns, then the rest, skipping named columns no row has' do
      columns = table(rows_value, columns: { 'project' => 'Project', 'personal_id' => 'HMIS Personal ID' }).columns

      expect(columns.keys).to eq(['group', 'project', 'id'])
      expect(columns).to include('group' => 'Group', 'project' => 'Project', 'id' => 'Id')
    end

    it 'relabels group when asked' do
      expect(table(rows_value, columns: { 'group' => 'Overlap' }).columns['group']).to eq('Overlap')
    end

    it 'orders unnamed keys by first appearance' do
      expect(table([{ b: 1 }, { a: 1, b: 2 }]).columns.keys).to eq(['b', 'a'])
    end

    it 'is empty when the value is not tabular' do
      expect(table([[1, 2]]).columns).to eq({})
    end
  end

  describe '#to_html' do
    it 'escapes cell text and emits no script tag' do
      html = table([{ project: '<script>x</script>' }]).to_html

      expect(Capybara.string(html)).to have_css('td', text: '<script>x</script>', exact_text: true)
      expect(html).not_to include('<script')
    end

    it 'escapes html-safe cell values' do
      html = table([{ 'a' => '<script>x</script>'.html_safe }]).to_html

      expect(html).to include('&lt;script&gt;')
      expect(html).not_to include('<script>')
    end

    it 'puts the header row in tbody so sticky thead styling does not apply' do
      html = table([{ a: 1 }]).to_html

      expect(html).not_to include('<thead')
      expect(Capybara.string(html)).to have_css('table.table.table-sm.table-bordered.mb-0 tbody tr:first-child th', text: 'A')
    end

    it 'wraps the table in a scroll container so a wide table stays inside its cell' do
      expect(Capybara.string(table([{ a: 1 }]).to_html)).to have_css('div.overflow-auto > table', count: 1)
      expect(Capybara.string(table({ a: 1 }).to_html)).to have_css('div.overflow-auto > table', count: 1)
    end

    it 'keeps every header title on one line' do
      html = table([{ a: 1, b: 2 }], columns: { 'a' => 'A long column title' }).to_html
      page = Capybara.string(html)

      expect(page).to have_css('th.text-nowrap', count: 2)
      expect(page).not_to have_css('th:not(.text-nowrap)')
      expect(page).not_to have_css('td.text-nowrap')
    end

    it 'renders one body row per flattened row, with nil as an empty cell' do
      html = table([{ a: 1, b: nil }, { a: 2, b: 'x' }]).to_html
      cells = Capybara.string(html).all('tbody tr:not(:first-child)').map { |tr| tr.all('td').map(&:text) }

      expect(cells).to eq([['1', ''], ['2', 'x']])
    end

    it 'writes each group number once, in a cell spanning the rows of its group' do
      html = table([[{ id: 1 }, { id: 2 }, { id: 3 }], [{ id: 4 }]]).to_html
      rows = Capybara.string(html).all('tbody tr:not(:first-child)')

      expect(rows.map { |tr| tr.all('td').map(&:text) }).to eq([['1', '1'], ['2'], ['3'], ['2', '4']])
      expect(rows.map { |tr| tr.all('td[rowspan]').map { |td| [td.text, td[:rowspan]] } }).to eq([[['1', '3']], [], [], [['2', '1']]])
      expect(Capybara.string(html)).to have_css('td.align-middle[rowspan]', count: 2)
    end

    it 'renders a hash as one row per key, with the label beside its value' do
      html = table({ ga: 1, earned_amount: nil, snap: true }, columns: { 'ga' => 'General Assistance' }).to_html
      rows = Capybara.string(html).all('tbody tr').map { |tr| [tr.find('th').text, tr.find('td').text] }

      expect(rows).to eq([['General Assistance', '1'], ['Earned amount', ''], ['Snap', 'Yes']])
      page = Capybara.string(html)
      expect(page).to have_css('th.c-table__field-label[scope="row"]:not(.text-nowrap)', count: 3)
      expect(page).to have_css('td.text-nowrap', count: 3)
    end

    it 'keeps a one-row array of hashes as a header row over a value row' do
      html = table([{ a: 1, b: 2 }]).to_html
      rows = Capybara.string(html).all('tbody tr').map { |tr| [tr.all('th').map(&:text), tr.all('td').map(&:text)] }

      expect(rows).to eq([[['A', 'B'], []], [[], ['1', '2']]])
    end

    it 'formats booleans with the supplied formatter' do
      html = table([{ a: true, b: false }], boolean_formatter: ->(v) { v ? 'Y!' : 'N!' }).to_html

      expect(Capybara.string(html).all('td').map(&:text)).to eq(['Y!', 'N!'])
    end

    it 'falls back to pretty JSON in a pre for values that cannot be flattened' do
      html = table([[1, 2]]).to_html

      expect(Capybara.string(html).find('pre').text).to eq(JSON.pretty_generate([[1, 2]]))
      expect(html).not_to include('<table')
    end

    it 'is empty for an empty array' do
      expect(table([]).to_html).to eq('')
    end

    it 'is empty for a hash with no keys' do
      expect(table({}).to_html).to eq('')
    end

    it 'is empty for rows that have no columns' do
      expect(table([{}]).to_html).to eq('')
    end
  end
end
