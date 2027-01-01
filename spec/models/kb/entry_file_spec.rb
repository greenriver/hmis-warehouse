###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'
require 'tmpdir'

RSpec.describe Kb::EntryFile, type: :model do
  around do |example|
    Dir.mktmpdir do |dir|
      @root = dir
      example.run
    end
  end

  def read(text)
    File.binwrite(File.join(@root, 'entry.md'), text)
    described_class.read(@root, 'entry.md')
  end

  it 'splits a file into frontmatter and body' do
    file = read("---\ntitle: Café\ntopics:\n  - exit\n---\n\nThe body.\n\n---\n\nMore.\n")

    expect(file).to have_attributes(
      slug: 'entry',
      frontmatter: { 'title' => 'Café', 'topics' => ['exit'] },
      body: "The body.\n\n---\n\nMore.",
    )
  end

  {
    'text that is not UTF-8' => ["---\ntitle: Caf\xE9\n---\n", 'file is not valid UTF-8'],
    'a file with no frontmatter' => ["Text\n", /\Amust start with frontmatter/],
    'frontmatter that is never closed' => ["---\ntitle: A\n", /\Amust start with frontmatter/],
    'frontmatter that is a list' => ["---\n- title\n---\n", /must be a mapping/],
    'empty frontmatter' => ["---\n\n---\n", /must be a mapping/],
    'repeated fields' => [
      "---\ntitle: A\nsummary: B\ntitle: C\nsummary: D\n---\n",
      'frontmatter repeats `title`, `summary`',
    ],
    # The unquoted colon is on the file's third line
    'invalid YAML' => ["---\ntitle: A\nsummary: Exits: how to\n---\n", /not valid YAML at line 3: .*quoting/],
    'a value YAML reads as a date' => ["---\ntitle: 2026-01-01\n---\n", /has a value that can't be read: .*Date.*quoting/],
  }.each do |description, (text, message)|
    it "rejects #{description}" do
      expect { read(text) }.to raise_error(Kb::EntryFile::ParseError, message)
    end
  end

  it 'allows a field name to repeat inside another field' do
    file = read("---\ntitle: A\nother:\n  title: B\n---\n")

    expect(file.frontmatter).to eq({ 'title' => 'A', 'other' => { 'title' => 'B' } })
  end
end
