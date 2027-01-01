###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Kb::Visibility, type: :model do
  def entry(portals, requires_features: [])
    Kb::Entry.new(
      slug: 'a/b',
      title: 'A title',
      summary: 'A summary',
      body: 'The body.',
      portals: portals,
      requires_features: requires_features,
    )
  end

  [
    # Reader's app, entry's portals, whether it is listed
    ['warehouse', ['warehouse'], true],
    ['warehouse', ['warehouse', 'hmis'], true],
    ['warehouse', ['hmis'], false],
    ['hmis', ['hmis'], true],
    ['hmis', ['warehouse', 'hmis'], true],
    ['hmis', ['warehouse'], false],
  ].each do |portal, entry_portals, listed|
    it "#{listed ? 'lists' : 'does not list'} an entry for #{entry_portals.join(' and ')} in #{portal}" do
      visibility = described_class.new(portal: portal)

      expect(visibility.listed?(entry(entry_portals))).to be(listed)
      expect(visibility.for_app?(entry(entry_portals))).to be(listed)
    end
  end

  it 'does not list an entry whose features are off, though it is still for the app' do
    allow(GrdaWarehouse::Config).to receive(:cas_enabled?).and_return(false)
    visibility = described_class.new(portal: 'warehouse')
    cas_entry = entry(['warehouse'], requires_features: ['cas'])

    expect(visibility.listed?(cas_entry)).to be(false)
    expect(visibility.for_app?(cas_entry)).to be(true)

    allow(GrdaWarehouse::Config).to receive(:cas_enabled?).and_return(true)
    expect(visibility.listed?(cas_entry)).to be(true)
  end

  it 'has a rule for every app an entry can be for, and rejects an unknown one' do
    expect(described_class::LISTED_PORTALS.keys).to match_array(Kb::Entry::PORTALS)
    expect { described_class.new(portal: 'cas') }.to raise_error(KeyError)
  end
end
