###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Kb::EntryImage, type: :model do
  describe '.resolve' do
    let(:image_paths) { ['top.png', 'a/form.png', 'a/images/form.png', 'clients/photo.jpg'] }

    [
      # Image target, entry it is in, image it points to
      ['form.png', 'a/b', 'a/form.png'],
      ['./form.png', 'a/b', 'a/form.png'],
      ['images/form.png', 'a/b', 'a/images/form.png'],
      ['../clients/photo.jpg', 'a/b', 'clients/photo.jpg'],
      ['../top.png', 'a/b', 'top.png'],
      ['missing.png', 'a/b', nil],
      ['../../clients/photo.jpg', 'a/b', nil],
      ['/a/form.png', 'a/b', nil],
      ['https://example.com/form.png', 'a/b', nil],
      ['', 'a/b', nil],
    ].each do |target, from_slug, expected|
      it "resolves #{target.inspect} in #{from_slug} to #{expected.inspect}" do
        expect(described_class.resolve(target, from_slug: from_slug, image_paths: image_paths)).to eq(expected)
      end
    end
  end

  it 'recognizes supported image types' do
    ['a.png', 'a/b.jpg', 'a.jpeg', 'a.gif', 'a.webp'].each do |path|
      expect(described_class.image_path?(path)).to be(true), path
    end
    ['a.svg', 'a.PNG', 'a.md', 'png', ''].each do |path|
      expect(described_class.image_path?(path)).to be(false), path
    end
  end

  it 'gives the content type to serve an image with' do
    expect(described_class.content_type('a/b.jpg')).to eq('image/jpeg')
  end
end
