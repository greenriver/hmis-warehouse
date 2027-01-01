###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'
require 'tmpdir'

RSpec.describe Kb::Library, type: :model do
  around do |example|
    Dir.mktmpdir do |dir|
      @root = File.join(dir, 'kb')
      example.run
    end
  end

  def write_entry(slug, body: 'The body.', **fields)
    path = File.join(@root, "#{slug}.md")
    frontmatter = { title: 'A title', summary: 'A summary', portals: ['warehouse'] }.merge(fields).deep_stringify_keys
    FileUtils.mkdir_p(File.dirname(path))
    File.write(path, "#{frontmatter.to_yaml}---\n\n#{body}\n")
  end

  def write_index(folder, **fields)
    path = File.join(@root, folder, 'index.md')
    FileUtils.mkdir_p(File.dirname(path))
    File.write(path, "#{fields.deep_stringify_keys.to_yaml}---\n")
  end

  def slugs(entries)
    entries.map(&:slug)
  end

  let(:library) { Kb::Library.new(portal: 'warehouse', root: @root) }

  it 'reads an entry' do
    write_entry('enrollments/exits/enrollment-exit', title: 'Exits', summary: 'Leaving', topics: ['exit'], search_terms: ['discharge'])

    expect(library.find_by_slug('enrollments/exits/enrollment-exit')).to have_attributes(
      title: 'Exits',
      summary: 'Leaving',
      body: 'The body.',
      topics: ['exit'],
      search_terms: ['discharge'],
      portals: ['warehouse'],
      folders: ['enrollments', 'exits'],
      available?: true,
    )
  end

  it 'reads an entry without the optional lists' do
    write_entry('a/b')

    expect(library.find_by_slug('a/b')).to have_attributes(requires_features: [], topics: [], search_terms: [])
  end

  describe 'images' do
    def write_file(path)
      full_path = File.join(@root, path)
      FileUtils.mkdir_p(File.dirname(full_path))
      File.write(full_path, 'content')
    end

    it 'finds images by their path in kb/, and no other files' do
      write_entry('clients/add-a-client')
      write_file('clients/images/form.png')
      write_file('clients/images/diagram.svg')
      write_file('../outside.png')

      expect(library.image_paths).to contain_exactly('clients/images/form.png')
      expect(library.find_image('clients/images/form.png')).to eq(Pathname(@root).join('clients/images/form.png'))
      [
        'clients/images/missing.png',
        'clients/images/diagram.svg',
        'clients/add-a-client.md',
        '../outside.png',
        File.join(@root, 'clients/images/form.png'),
      ].each do |path|
        expect(library.find_image(path)).to be_nil, path
      end
    end

    it 'does not treat images as entries' do
      write_entry('clients/add-a-client')
      write_file('clients/images/form.png')

      expect(library.slugs).to eq(['clients/add-a-client'])
    end

    it 'finds none while kb/ is missing' do
      expect(library.image_paths).to be_empty
    end

    it 'searches the description of an image but not its path' do
      write_entry('clients/add-a-client', body: '![Blank intake form](images/screenshot.png)')

      expect(slugs(library.search('intake'))).to eq(['clients/add-a-client'])
      expect(library.search('screenshot')).to eq([])
    end
  end

  it 'finds nothing while kb/ is missing or empty' do
    expect(library.all).to eq([])
    expect(library.find_by_slug('a/b')).to be_nil
    expect(library.for_topic('a')).to eq([])

    FileUtils.mkdir_p(@root)
    expect(described_class.new(portal: 'warehouse', root: @root).all).to eq([])
  end

  it 'needs to know which app the reader is in' do
    expect { described_class.new(root: @root) }.to raise_error(ArgumentError, /portal/)
    expect { described_class.new(portal: 'unknown', root: @root) }.to raise_error(KeyError)
  end

  it 'lists, finds and searches only entries for the app, but reads every entry' do
    write_entry('a/both', portals: ['warehouse', 'hmis'], topics: ['topic'])
    write_entry('a/hmis', portals: ['hmis'], topics: ['topic'])
    write_entry('a/warehouse', portals: ['warehouse'], topics: ['topic'])

    { 'warehouse' => ['a/both', 'a/warehouse'], 'hmis' => ['a/both', 'a/hmis'] }.each do |portal, listed_slugs|
      library = described_class.new(portal: portal, root: @root)

      expect(slugs(library.listed)).to eq(listed_slugs)
      expect(slugs(library.for_topic('topic'))).to eq(listed_slugs)
      expect(slugs(library.for_topics(['topic']))).to eq(listed_slugs)
      expect(slugs(library.search('title'))).to eq(listed_slugs)

      every_slug = ['a/both', 'a/hmis', 'a/warehouse']
      expect(slugs(library.all)).to eq(every_slug)
      expect(library.slugs).to eq(every_slug)
      expect(every_slug.map { |slug| library.find_by_slug(slug) }).to all(be_present)
    end
  end

  it 'does not treat an index.md as an entry' do
    write_entry('a/b')
    write_index('a', title: 'A title', summary: 'A summary', position: 1)

    expect(slugs(library.all)).to eq(['a/b'])
    expect(library.slugs).to eq(['a/b'])
    expect(library.find_by_slug('a/index')).to be_nil
    expect(slugs(library.search('title'))).to eq(['a/b'])
  end

  describe '#categories' do
    it 'builds the tree from listed entries and index.md files' do
      write_index('a', title: 'Second', summary: 'About a', position: 2)
      write_index('b', title: 'First', summary: 'About b', position: 1)
      write_index('b/hud', title: 'HUD', summary: 'About HUD')
      write_index('c', title: 'HMIS only', summary: 'About c', position: 3)
      write_index('d', title: 'Empty', summary: 'About d', position: 4)
      write_entry('a/x')
      write_entry('a/y', portals: ['hmis'])
      write_entry('b/hud/x')
      write_entry('c/x', portals: ['hmis'])

      first, second = library.categories
      expect(library.categories.map(&:name)).to eq(['First', 'Second'])
      expect(first).to have_attributes(slug: 'b', summary: 'About b', entries: [])
      expect(first.subcategories.map(&:name)).to eq(['HUD'])
      expect(slugs(second.entries)).to eq(['a/x'])
    end

    it 'names the file when an index.md cannot be parsed' do
      write_entry('a/b')
      File.write(File.join(@root, 'a/index.md'), 'No frontmatter')

      expect { library.categories }.to raise_error(Kb::EntryFile::ParseError, /\Aa\/index\.md: /)
    end
  end

  it 'reads an index.md with no newline after its frontmatter' do
    write_entry('a/b')
    File.write(File.join(@root, 'a/index.md'), "---\ntitle: Reports\n---")

    expect(library.categories.map(&:name)).to eq(['Reports'])
  end

  describe '#find_category' do
    it 'finds a top-level category that leads to a listed entry' do
      write_index('a', title: 'Reports', summary: 'About a', position: 1)
      write_entry('a/hud/x')
      write_entry('b/x', portals: ['hmis'])

      expect(library.find_category('a')).to have_attributes(slug: 'a', name: 'Reports')
      expect(library.find_category('a/hud')).to be_nil
      expect(library.find_category('b')).to be_nil
      expect(library.find_category('unknown')).to be_nil
      expect(library.find_category(nil)).to be_nil
    end
  end

  it 'does not find files outside kb/' do
    File.write(File.join(File.dirname(@root), 'secret.md'), "---\ntitle: x\n---\n")
    write_entry('a/b')

    expect(library.find_by_slug('../secret')).to be_nil
  end

  it 'finds every entry that declares a topic, in any folder' do
    write_entry('cas/referrals', topics: ['referrals'])
    write_entry('hmis/ce/sending', topics: ['other', 'referrals'])
    write_entry('hmis/other')

    expect(slugs(library.for_topic('referrals'))).to eq(['cas/referrals', 'hmis/ce/sending'])
    expect(library.for_topic('unknown')).to eq([])
  end

  describe '#for_topics' do
    it 'follows the order of the topics, listing an entry once' do
      write_entry('a/both', topics: ['general', 'specific'])
      write_entry('a/general', topics: ['general'])
      write_entry('b/specific', topics: ['specific'])

      expect(slugs(library.for_topics(['specific', 'general']))).to eq(['a/both', 'b/specific', 'a/general'])
      expect(slugs(library.for_topics(['general', 'specific']))).to eq(['a/both', 'a/general', 'b/specific'])
    end

    it 'skips unknown topics, and finds nothing for an empty list' do
      write_entry('a/b', topics: ['known'])

      expect(slugs(library.for_topics(['unknown', 'known']))).to eq(['a/b'])
      expect(library.for_topics(['unknown'])).to eq([])
      expect(library.for_topics([])).to eq([])
    end

    it 'leaves out unavailable entries' do
      allow(GrdaWarehouse::Config).to receive(:cas_enabled?).and_return(false)
      write_entry('a/available', topics: ['referrals'])
      write_entry('a/unavailable', topics: ['referrals'], requires_features: ['cas'])

      expect(slugs(library.for_topics(['referrals']))).to eq(['a/available'])
    end
  end

  it 'does not count a slug or file name as a topic' do
    write_entry('cas/referrals')

    expect(library.for_topic('cas/referrals')).to eq([])
    expect(library.for_topic('referrals')).to eq([])
  end

  it 'names the file when an entry cannot be parsed' do
    write_entry('a/b')
    File.write(File.join(@root, 'a/b.md'), 'No frontmatter')

    expect { library.all }.to raise_error(Kb::EntryFile::ParseError, /\Aa\/b\.md: /)
  end

  describe '#search' do
    def search(query)
      slugs(library.search(query))
    end

    it 'finds other forms of a word, in any field' do
      write_entry('a/body', body: 'Merging two records.')
      write_entry('a/other')
      write_entry('a/summary', summary: 'How to merge')
      write_entry('a/title', title: 'Merged clients')

      expect(search('merge')).to eq(['a/title', 'a/summary', 'a/body'])
    end

    it 'ranks several words in a title or summary above a body that repeats them' do
      write_entry('a/body', body: 'You can merge clients. ' * 10)
      write_entry('a/summary', summary: 'How to merge two or more duplicate records for clients')
      write_entry('a/title', title: 'How to merge two or more duplicate records for clients')
      write_entry('a/title-and-summary', title: 'Merging', summary: 'For duplicate clients')

      results = search('merge clients')
      expect(results.first).to eq('a/title')
      expect(results[1..2]).to contain_exactly('a/summary', 'a/title-and-summary')
      expect(results.last).to eq('a/body')
    end

    it 'finds a search term, ranking it above a match in the body alone' do
      write_entry('a/body', body: 'You can discharge a client. ' * 10)
      write_entry('a/other')
      write_entry('a/term', title: 'Exit a client', search_terms: ['discharge', 'move out'])

      expect(search('discharge')).to eq(['a/term', 'a/body'])
      expect(search('discharge client')).to eq(['a/term', 'a/body'])
      expect(search('moving out')).to eq(['a/term'])
    end

    it 'finds a search term with or without its hyphen' do
      write_entry('a/hyphen', search_terms: ['check-out'])
      write_entry('a/space', search_terms: ['check out'])

      expect(search('check-out')).to contain_exactly('a/hyphen', 'a/space')
      expect(search('check out')).to contain_exactly('a/hyphen', 'a/space')
    end

    it 'finds each word of a pair joined by a slash' do
      write_entry('a/body', body: 'Exit data appears on the CAPER.')
      write_entry('a/title', title: 'APR/CAPER')

      expect(search('caper')).to eq(['a/title', 'a/body'])
      expect(search('apr')).to eq(['a/title'])
      expect(search('CAPER/APR')).to eq(['a/title'])
    end

    it 'matches hyphenated words with the same words written separately' do
      write_entry('a/hyphen', body: 'Open the sign-in page.')
      write_entry('a/space', body: 'How to sign in.')

      expect(search('sign-in')).to contain_exactly('a/hyphen', 'a/space')
      expect(search('sign in')).to contain_exactly('a/hyphen', 'a/space')
    end

    it 'searches the text of a link but not its target' do
      write_entry('a/link', body: 'See [merging records](../clients/duplicates.md) (for admins).')

      expect(search('merging')).to eq(['a/link'])
      expect(search('admins')).to eq(['a/link'])
      expect(search('clients')).to eq([])
      expect(search('duplicates')).to eq([])
    end

    it 'finds only entries with every word, ignoring common ones' do
      write_entry('a/both', title: 'Upload', body: 'Choose a file.')
      write_entry('a/one', title: 'Upload')

      expect(search('how do I upload a file')).to eq(['a/both'])
    end

    it 'finds misspelled titles' do
      write_entry('a/other', title: 'Reports')
      write_entry('a/title', title: 'Duplicate clients')

      expect(search('duplciate')).to eq(['a/title'])
    end

    it 'does not look for similar spellings in search terms' do
      write_entry('a/term', search_terms: ['discharge'])

      expect(search('dischrage')).to eq([])
    end

    it 'does not look for similar spellings of a short query, but still finds exact matches' do
      write_entry('a/exit', title: 'Record an exit')
      write_entry('a/search', title: 'Search for a client')

      expect(search('food')).to eq([])
      expect(search('exit')).to eq(['a/exit'])
    end

    it 'does not add similar spellings to exact matches' do
      write_entry('a/exact', body: 'About clinics.')
      write_entry('a/similar', title: 'Clients')

      expect(search('clinic')).to eq(['a/exact'])
      expect(search('clinci')).to eq(['a/similar'])
    end

    it 'finds nothing for blank or unrelated text, or when there are no entries' do
      expect(search('merge')).to eq([])

      write_entry('a/b')
      expect(described_class.new(portal: 'warehouse', root: @root).search('merge')).to eq([])
      [nil, '', '  ', "\0", '-', '/'].each { |query| expect(library.search(query)).to eq([]) }
    end

    it 'treats quotes, operators and placeholders in the query and entries as text' do
      write_entry('a/b', title: "Client's file :query ? \\", body: "It's 'quoted' :entries")

      expect(slugs(described_class.new(portal: 'warehouse', root: @root).search("client's file"))).to eq(['a/b'])
      ["' OR 1=1 --", '& | ! ( :*', '"', ':query', "\\'"].each do |query|
        expect { library.search(query) }.not_to raise_error
      end
    end

    it 'does not leave out entries with a word that follows a hyphen' do
      write_entry('a/referrals', title: 'Coordinated entry - referrals')
      write_entry('a/setup', title: 'Coordinated entry setup')

      expect(search('Coordinated entry - referrals')).to eq(['a/referrals'])
      expect(search('entry -referrals')).to eq(['a/referrals'])
      expect(search('-referrals')).to eq(['a/referrals'])
    end

    it 'requires every word, even with "or" or quotes' do
      write_entry('a/both', title: 'Merge and upload')
      write_entry('a/one', title: 'Merge')

      expect(search('merge or upload')).to eq(['a/both'])
      expect(search('"upload merge"')).to eq(['a/both'])
    end

    it 'searches the text of a callout but not its marker' do
      write_entry('a/callouts', body: "> [!NOTE]\n> Be careful.\n\n> [!WARNING]\n> Check twice.")
      write_entry('a/words', body: 'Add a case note. Heed the warning.')

      expect(search('note')).to eq(['a/words'])
      expect(search('warning')).to eq(['a/words'])
      expect(search('careful')).to eq(['a/callouts'])
    end
  end

  describe 'keeping parsed files between instances' do
    before do
      stub_const('Kb::Library::DEFAULT_ROOT', @root)
      write_index('a', title: 'Reports')
      write_entry('a/b', title: 'Before')
      allow(Kb::EntryFile).to receive(:read).and_call_original
    end

    # Clears what a spec cached, and restores anything that was cached before it
    around do |example|
      cached_files = described_class.instance_variable_get(:@files)
      cached_image_paths = described_class.instance_variable_get(:@image_paths)
      described_class.instance_variable_set(:@files, nil)
      described_class.instance_variable_set(:@image_paths, nil)
      example.run
    ensure
      described_class.instance_variable_set(:@files, cached_files)
      described_class.instance_variable_set(:@image_paths, cached_image_paths)
    end

    def stub_reloading(enabled)
      allow(Rails.application.config).to receive(:reloading_enabled?).and_return(enabled)
    end

    # Uses both entries and index.md files, and returns the entry's title
    def use_new_instance(**options)
      library = described_class.new(portal: 'warehouse', **options)
      expect(library.categories.map(&:name)).to eq(['Reports'])
      library.all.first.title
    end

    def expect_reads_per_file(count)
      ['a/b.md', 'a/index.md'].each do |path|
        expect(Kb::EntryFile).to have_received(:read).with(@root, path).exactly(count).times
      end
    end

    it 'reads the default root once when code reloading is off' do
      stub_reloading(false)

      expect(use_new_instance).to eq('Before')
      write_entry('a/b', title: 'After')
      expect(use_new_instance).to eq('Before')
      expect_reads_per_file(1)
    end

    it 'reads the default root once per instance when code reloading is on' do
      stub_reloading(true)

      expect(use_new_instance).to eq('Before')
      write_entry('a/b', title: 'After')
      expect(use_new_instance).to eq('After')
      expect_reads_per_file(2)
    end

    it 'always reads another root again' do
      stub_reloading(false)
      stub_const('Kb::Library::DEFAULT_ROOT', File.join(@root, 'other'))

      expect(use_new_instance(root: @root)).to eq('Before')
      write_entry('a/b', title: 'After')
      expect(use_new_instance(root: @root)).to eq('After')
      expect_reads_per_file(2)
    end

    it 'keeps image paths under the same conditions' do
      image_paths = -> { described_class.new(portal: 'warehouse', root: @root).image_paths.to_a }
      File.write(File.join(@root, 'a/first.png'), 'content')

      stub_reloading(false)
      expect(image_paths.call).to eq(['a/first.png'])
      File.write(File.join(@root, 'a/second.png'), 'content')
      expect(image_paths.call).to eq(['a/first.png'])

      stub_reloading(true)
      expect(image_paths.call).to eq(['a/first.png', 'a/second.png'])

      stub_reloading(false)
      stub_const('Kb::Library::DEFAULT_ROOT', File.join(@root, 'other'))
      expect(image_paths.call).to eq(['a/first.png', 'a/second.png'])
    end

    it 'notices a feature changing after the files were cached' do
      stub_reloading(false)
      write_entry('a/cas', requires_features: ['cas'])

      allow(GrdaWarehouse::Config).to receive(:cas_enabled?).and_return(false)
      expect(slugs(described_class.new(portal: 'warehouse').listed)).to eq(['a/b'])

      allow(GrdaWarehouse::Config).to receive(:cas_enabled?).and_return(true)
      expect(slugs(described_class.new(portal: 'warehouse').listed)).to eq(['a/b', 'a/cas'])
      expect_reads_per_file(1)
    end
  end

  describe 'entries that require features' do
    before { write_entry('ce/referrals', requires_features: ['hmis', 'cas'], topics: ['referrals']) }

    def set_features(hmis:, cas:)
      allow(HmisEnforcement).to receive(:hmis_enabled?).and_return(hmis)
      allow(GrdaWarehouse::Config).to receive(:cas_enabled?).and_return(cas)
    end

    it 'includes them in topic lookup when every feature is on' do
      set_features(hmis: true, cas: true)

      expect(slugs(library.for_topic('referrals'))).to eq(['ce/referrals'])
    end

    it 'leaves them out of browsing and topic lookup, but not slug lookup or the full list, when any feature is off' do
      set_features(hmis: true, cas: false)

      expect(library.listed).to eq([])
      expect(library.for_topic('referrals')).to eq([])
      expect(library.find_by_slug('ce/referrals')).to have_attributes(available?: false)
      expect(slugs(library.all)).to eq(['ce/referrals'])
    end

    it 'includes them in search only when every feature is on' do
      set_features(hmis: true, cas: false)
      expect(library.search('title')).to eq([])

      set_features(hmis: true, cas: true)
      expect(slugs(library.search('title'))).to eq(['ce/referrals'])
    end

    it 'notices a feature changing after entries were read' do
      set_features(hmis: true, cas: false)
      expect(library.for_topic('referrals')).to eq([])

      set_features(hmis: true, cas: true)
      expect(slugs(library.for_topic('referrals'))).to eq(['ce/referrals'])
    end
  end
end
