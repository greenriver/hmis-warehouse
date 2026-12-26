###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Kb::EntryLink, type: :model do
  describe '.resolve' do
    let(:slugs) { ['top', 'a/b', 'a/c', 'clients/duplicates'] }

    [
      # Link target, entry it is in, slug it points to
      ['c.md', 'a/b', 'a/c'],
      ['./c.md', 'a/b', 'a/c'],
      ['../clients/duplicates.md', 'a/b', 'clients/duplicates'],
      ['../top.md', 'a/b', 'top'],
      ['a/b.md', 'top', 'a/b'],
      ['missing.md', 'a/b', nil],
      ['../../clients/duplicates.md', 'a/b', nil],
      ['/a/c.md', 'a/b', nil],
      ['c', 'a/b', nil],
      ['https://example.com/c.md', 'a/b', nil],
    ].each do |target, from_slug, expected|
      it "resolves #{target} in #{from_slug} to #{expected.inspect}" do
        expect(described_class.resolve(target, from_slug: from_slug, slugs: slugs)).to eq(expected)
      end
    end
  end

  it 'recognizes external links' do
    ['https://example.com', 'HTTP://example.com', 'ftp://example.com', 'mailto:a@example.com'].each do |target|
      expect(described_class.external?(target)).to be(true), target
    end
    ['/admin/roles', '../a/b.md', '//example.com', 'javascript:alert(1)'].each do |target|
      expect(described_class.external?(target)).to be(false), target
    end
  end

  it 'recognizes plain paths to warehouse pages, other than the knowledge base' do
    ['/admin/roles', '/hud_reports', '/kbx'].each do |target|
      expect(described_class.warehouse_page_path?(target)).to be(true), target
    end
    ['/', '/kb', '/kb/a/b', '//example.com', '/admin/roles?a=1', '/admin/roles#a', '/a/b.md', 'admin/roles'].each do |target|
      expect(described_class.warehouse_page_path?(target)).to be(false), target
    end
  end
end
