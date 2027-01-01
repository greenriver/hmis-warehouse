###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Kb::Category, type: :model do
  def entry(slug)
    Kb::Entry.new(slug: slug, title: 'A title', summary: 'A summary', body: 'The body.')
  end

  def tree(entries, index_fields: {})
    described_class.tree(entries, index_fields: index_fields)
  end

  it 'nests folders, and sorts subfolders by name' do
    overview = entry('coordinated-entry/overview')
    declining = entry('coordinated-entry/referrals/declining')
    scoring = entry('coordinated-entry/assessments/scoring')

    categories = tree([declining, scoring, overview])

    coordinated_entry = categories.sole
    expect(coordinated_entry).to have_attributes(name: 'Coordinated entry', slug: 'coordinated-entry')
    expect(coordinated_entry.entries).to eq([overview])
    expect(coordinated_entry.subcategories.map(&:name)).to eq(['Assessments', 'Referrals'])
    expect(coordinated_entry.subcategories.map(&:folders)).to eq([['coordinated-entry', 'assessments'], ['coordinated-entry', 'referrals']])
    expect(coordinated_entry.subcategories.last.entries).to eq([declining])
  end

  it 'includes a folder that holds only subfolders' do
    categories = tree([entry('a/b/c')])

    expect(categories.first).to have_attributes(folders: ['a'], entries: [])
  end

  it 'sorts top-level folders by position, with any that have none last' do
    index_fields = {
      'a' => { 'title' => 'A', 'position' => 10 },
      'b' => { 'title' => 'B', 'position' => 2 },
    }
    categories = tree([entry('a/x'), entry('aa/x'), entry('b/x')], index_fields: index_fields)

    expect(categories.map(&:folders)).to eq([['b'], ['a'], ['aa']])
  end

  it 'takes names and summaries from index fields, and otherwise names a folder from its folder name' do
    index_fields = {
      'reports' => { 'title' => 'All reports', 'summary' => 'About reports', 'position' => 1 },
      'reports/hud' => { 'title' => 'HUD', 'summary' => 'About HUD reports' },
    }
    entries = [entry('reports/hud/apr'), entry('reports/data-quality/a')]
    reports = tree(entries, index_fields: index_fields).sole

    expect(reports).to have_attributes(name: 'All reports', summary: 'About reports')
    data_quality, hud = reports.subcategories
    expect(data_quality).to have_attributes(name: 'Data quality', summary: nil)
    expect(hud).to have_attributes(name: 'HUD', summary: 'About HUD reports')
  end

  it 'leaves out folders that have index fields but no entries' do
    expect(tree([], index_fields: { 'a' => { 'title' => 'A', 'position' => 1 } })).to eq([])
  end
end
