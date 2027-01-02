###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'
require 'tmpdir'

RSpec.describe Kb::ContentValidator, type: :model do
  around do |example|
    Dir.mktmpdir do |dir|
      @root = File.join(dir, 'kb')
      example.run
    end
  end

  def write(path, content)
    full_path = File.join(@root, path)
    FileUtils.mkdir_p(File.dirname(full_path))
    File.write(full_path, content)
  end

  def write_entry(path, body: 'The body.', **fields)
    frontmatter = { title: 'A title', summary: 'A summary', portals: ['warehouse'] }.merge(fields).compact.deep_stringify_keys
    write(path, "#{frontmatter.to_yaml}---\n\n#{body}\n")
  end

  def write_index(folder, body: '', **fields)
    frontmatter = { title: 'A category', summary: 'A summary' }.merge(fields).compact.deep_stringify_keys
    write("#{folder}/index.md", "#{frontmatter.to_yaml}---\n#{body}")
  end

  # Gives each top-level folder a valid index.md if the example didn't write one, so that examples about
  # something else don't get an error for it
  def add_missing_indexes
    folders = Dir.children(@root).select { |name| File.directory?(File.join(@root, name)) }
    folders.sort.each.with_index(100) do |folder, position|
      write_index(folder, position: position) unless File.exist?(File.join(@root, folder, 'index.md'))
    end
  end

  let(:errors) do
    add_missing_indexes if File.directory?(@root)
    described_class.new(root: @root).errors
  end

  it 'passes while kb/ is missing' do
    expect(errors).to eq([])
  end

  it 'passes while kb/ is empty' do
    FileUtils.mkdir_p(@root)

    expect(errors).to eq([])
  end

  it 'passes an entry that uses every field' do
    write_entry('a/b-2/c.md', portals: ['warehouse', 'hmis'], requires_features: ['hmis', 'hmis_ce', 'cas'], topics: ['t'], sources: ['app/a.rb'])

    expect(errors).to eq([])
  end

  describe 'frontmatter' do
    it 'must be present' do
      write('a/b.md', "Just a body.\n")

      expect(errors).to eq(['kb/a/b.md: must start with frontmatter between two `---` lines'])
    end

    it 'must be valid YAML' do
      write('a/b.md', "---\ntitle: One: two\n---\n\nBody\n")

      expect(errors).to eq(['kb/a/b.md: frontmatter is not valid YAML at line 2: mapping values are not allowed in this context (quoting the value may fix it)'])
    end

    it 'names the line and reason for other YAML errors' do
      write('a/b.md', "---\ntitle: T\nsummary: `Exit` ends it\n---\n\nBody\n")

      expect(errors).to eq(['kb/a/b.md: frontmatter is not valid YAML at line 3: found character that cannot start any token (quoting the value may fix it)'])
    end

    it 'cannot have values YAML reads as unsupported types' do
      write('a/b.md', "---\ntitle: 2026-01-01\nsummary: S\n---\n\nBody\n")

      expect(errors).to contain_exactly(start_with("kb/a/b.md: frontmatter has a value that can't be read: ").and(include('Date')))
    end

    it 'cannot repeat a field' do
      write('a/b.md', "---\ntitle: T\nsummary: S\ntopics:\n  - x\ntopics:\n  - y\n---\n\nBody\n")

      expect(errors).to eq(['kb/a/b.md: frontmatter repeats `topics`'])
    end

    it 'must be a mapping' do
      write('a/b.md', "---\n- title\n---\n\nBody\n")

      expect(errors).to eq(['kb/a/b.md: frontmatter must be a mapping of fields to values'])
    end

    it 'must have a title, summary and portals' do
      write_entry('a/b.md', title: nil, summary: '', portals: nil)

      expect(errors).to contain_exactly(
        'kb/a/b.md: missing required field `title`',
        'kb/a/b.md: missing required field `portals`',
        'kb/a/b.md: `summary` must be text, and not blank',
      )
    end

    it 'cannot have unknown fields' do
      write_entry('a/b.md', topic: ['x'])

      expect(errors).to eq(['kb/a/b.md: unknown field `topic`'])
    end

    it 'cannot use the old name for requires_features' do
      write_entry('a/b.md', 'requires' => ['hmis'])

      expect(errors).to eq(['kb/a/b.md: unknown field `requires`'])
    end

    it 'must use lists where lists are expected' do
      write_entry('a/b.md', requires_features: 'hmis', topics: [], sources: [1])

      expect(errors).to contain_exactly(
        'kb/a/b.md: `requires_features` must be a non-empty list of text values',
        'kb/a/b.md: `topics` must be a non-empty list of text values',
        'kb/a/b.md: `sources` must be a non-empty list of text values',
      )
    end

    it 'reports only the type of a field with the wrong type, not its contents' do
      write_entry('a/b.md', requires_features: { 'hmis' => true }, topics: 'Bad Topic')

      expect(errors).to contain_exactly(
        'kb/a/b.md: `requires_features` must be a non-empty list of text values',
        'kb/a/b.md: `topics` must be a non-empty list of text values',
      )
    end

    it 'must use topics that follow the rules for file names, without slashes' do
      write_entry('a/b.md', topics: ['ok-1', 'a/b', 'Exits', 'exit dates', 'x#y', '/a', 'a/'])

      expect(errors).to match(
        ['a/b', 'Exits', 'exit dates', 'x#y', '/a', 'a/'].map { |topic| start_with("kb/a/b.md: topic `#{topic}` can use only") },
      )
    end

    it 'can be for only known portals' do
      write_entry('a/b.md', portals: ['warehouse', 'cas'])

      expect(errors).to eq(['kb/a/b.md: unknown portal `cas` in `portals` (use warehouse, hmis)'])
    end

    it 'can require only known features' do
      write_entry('a/b.md', requires_features: ['hmis', 'hmsi'])

      expect(errors).to eq(['kb/a/b.md: unknown feature `hmsi` in `requires_features` (use hmis, hmis_ce, access_controls, cas)'])
    end
  end

  it 'reports a file that is not UTF-8' do
    write('a/b.md', "---\ntitle: caf\xE9\n---\n")

    expect(errors).to eq(['kb/a/b.md: file is not valid UTF-8'])
  end

  it 'reports an entry with no body' do
    write_entry('a/b.md', body: '')

    expect(errors).to eq(['kb/a/b.md: has no body'])
  end

  describe 'paths' do
    it 'reports bad file and folder names' do
      write_entry('My_Folder/a.b.md')

      expect(errors).to contain_exactly(
        'kb/My_Folder/a.b.md: name `My_Folder` can use only lowercase letters, numbers and hyphens',
        'kb/My_Folder/a.b.md: name `a.b` can use only lowercase letters, numbers and hyphens',
        'kb/My_Folder/index.md: name `My_Folder` can use only lowercase letters, numbers and hyphens',
      )
    end

    it 'reports an entry directly in kb/' do
      write_entry('a.md')

      expect(errors).to eq(['kb/a.md: must be in a folder, not directly in kb/'])
    end

    it 'reports files the lookup would ignore' do
      ['a/b.MD', 'a/c.PNG', 'a/d.svg'].each { |path| write(path, 'x') }

      problem = 'only .md files and images (.gif, .jpeg, .jpg, .png, .webp, in lowercase) are supported'
      expect(errors).to eq(["kb/a/b.MD: #{problem}", "kb/a/c.PNG: #{problem}", "kb/a/d.svg: #{problem}"])
    end

    it 'reports bad names of images and their folders' do
      write('a/images/form-1.png', 'x')
      write('a/My_Images/Screenshot (1).png', 'x')

      expect(errors).to eq(
        [
          'kb/a/My_Images/Screenshot (1).png: name `My_Images` can use only lowercase letters, numbers and hyphens',
          'kb/a/My_Images/Screenshot (1).png: name `Screenshot (1)` can use only lowercase letters, numbers and hyphens',
        ],
      )
    end

    it 'reports an entry that shares its path with a category' do
      write_entry('a/b.md')
      write_entry('a/b/c/d.md')
      write_entry('a/bc.md')

      expect(errors).to eq(['kb/a/b.md: has the same path as the category `a/b/`'])
    end

    it 'reports an entry that shares its path with a folder that has only an index.md' do
      write_entry('a/b.md')
      write_index('a/b')

      expect(errors).to eq(['kb/a/b.md: has the same path as the category `a/b/`'])
    end

    it 'accepts folders named topics and media' do
      write_entry('topics/b.md')
      write_entry('media/b.md')

      expect(errors).to eq([])
    end
  end

  describe 'index.md files' do
    # Unlike `errors`, doesn't add any missing index.md
    let(:index_errors) { described_class.new(root: @root).errors }

    it 'are required in top-level folders, but not in subfolders' do
      write_entry('a/b.md')
      write_entry('c/d/e.md')
      write_index('f', position: 1)
      write_entry('f/g/h.md')

      expect(index_errors).to eq(['kb/a: has no index.md', 'kb/c: has no index.md'])
    end

    it 'are still required in a top-level folder when a subfolder has one' do
      write_index('a/b')
      write_entry('a/b/c.md')

      expect(index_errors).to eq(['kb/a: has no index.md'])
    end

    it 'cannot be directly in kb/' do
      write('index.md', "---\ntitle: T\nsummary: S\n---\n")

      expect(index_errors).to eq(['kb/index.md: must be in a folder, not directly in kb/'])
    end

    it 'can have gaps between positions' do
      write_index('a', position: 7)
      write_index('b', position: 2)
      write_index('b/c')

      expect(index_errors).to eq([])
    end

    it 'must have a title and summary, and a position in a top-level folder' do
      write_index('a', title: nil)
      write_index('a/b', title: '', summary: nil)

      expect(index_errors).to contain_exactly(
        'kb/a/index.md: missing required field `title`',
        'kb/a/index.md: missing required field `position`',
        'kb/a/b/index.md: `title` must be text, and not blank',
        'kb/a/b/index.md: missing required field `summary`',
      )
    end

    it 'cannot have a position in a subfolder' do
      write_index('a', position: 1)
      write_index('a/b', position: 2)

      expect(index_errors).to eq(['kb/a/b/index.md: `position` is only for top-level folders'])
    end

    [0, -1, 1.5, '1', true, [1]].each do |position|
      it "cannot have the position #{position.inspect}" do
        write_index('a', position: position)

        expect(index_errors).to eq(['kb/a/index.md: `position` must be a positive whole number'])
      end
    end

    it 'cannot share a position' do
      write_index('a', position: 1)
      write_index('b', position: 1)
      write_index('c', position: 2)

      expect(index_errors).to eq(
        [
          'kb/a/index.md: `position` 1 is also used by kb/b/index.md',
          'kb/b/index.md: `position` 1 is also used by kb/a/index.md',
        ],
      )
    end

    it 'cannot have the other fields of an entry, or a body' do
      write_index('a', position: 1, portals: ['warehouse'], topics: ['x'], body: "\nText\n")

      expect(index_errors).to eq(
        [
          'kb/a/index.md: unknown field `portals`',
          'kb/a/index.md: unknown field `topics`',
          'kb/a/index.md: cannot have a body (put the text in an entry)',
        ],
      )
    end

    it 'report frontmatter that cannot be parsed' do
      write('a/index.md', "Just text.\n")

      expect(index_errors).to eq(['kb/a/index.md: must start with frontmatter between two `---` lines'])
    end
  end

  describe 'links' do
    def link_errors(body, **fields)
      write_entry('a/b.md', body: body, **fields)
      errors
    end

    it 'accepts entries by relative path, and external URLs' do
      write_entry('a/c.md')
      write_entry('d/e/f.md')
      body = <<~MD
        [Sibling](c.md), [sibling](./c.md), [other folder](../d/e/f.md),
        [HUD](https://example.com/x#part), [email](mailto:a@example.com), https://example.com
      MD

      expect(link_errors(body)).to eq([])
    end

    it 'rejects a link to an index.md' do
      write_index('a', position: 1)
      write_index('c', position: 2)

      expect(link_errors('[x](index.md) [y](../c/index.md)')).to eq(
        [
          'kb/a/b.md: link `index.md`: no entry has this path',
          'kb/a/b.md: link `../c/index.md`: no entry has this path',
        ],
      )
    end

    it 'does not report a link to an entry that fails to parse as broken' do
      write('a/c.md', 'No frontmatter')

      expect(link_errors('[x](c.md)')).to contain_exactly(start_with('kb/a/c.md: '))
    end

    not_a_path = "must be an external URL, a relative path to an entry's .md file, or a warehouse page such as /clients"
    not_a_page = 'no warehouse page has this path (paths with a record ID are not supported)'
    {
      'missing.md' => 'no entry has this path',
      'a/b.md' => 'no entry has this path',
      '../../kb/a/b.md' => 'no entry has this path',
      '../../docs/README.md' => 'no entry has this path',
      '#heading' => 'links to headings are not supported',
      'b.md#heading' => 'links to headings are not supported',
      'b' => not_a_path,
      '/kb' => not_a_path,
      '/kb/a/b' => not_a_path,
      '/a/b.md' => not_a_path,
      '/clients?q=a' => not_a_path,
      '//example.com/clients' => not_a_path,
      '/admin/no-such-page' => not_a_page,
      '/clients/1' => not_a_page,
      '/admin/access_overviews' => not_a_page, # a redirect
      '/hap_report/warehouse_reports/hap_reports/new' => not_a_page, # a route whose controller has no such action
      '/hmis/theme' => not_a_page, # a JSON endpoint
      'javascript:alert(1)' => not_a_path,
    }.each do |target, problem|
      it "rejects #{target}" do
        expect(link_errors("[x](#{target})")).to eq(["kb/a/b.md: link `#{target}`: #{problem}"])
      end
    end

    it 'accepts warehouse pages in an entry that is only for the warehouse' do
      body = '[Roles](/admin/roles) and [clients](/clients)'

      expect(link_errors(body)).to eq([])
    end

    it 'accepts a warehouse page whose route sets a param of its own' do
      expect(link_errors('[Rapid rehousing](/warehouse_reports/rrh)')).to eq([])
    end

    [['hmis'], ['warehouse', 'hmis']].each do |portals|
      it "rejects warehouse pages in an entry for #{portals.join(' and ')}" do
        expect(link_errors('[x](/clients)', portals: portals)).
          to eq(['kb/a/b.md: link `/clients`: only entries whose `portals` is just `warehouse` can link to warehouse pages'])
      end
    end

    it 'rejects a link with no target' do
      expect(link_errors('[x]()')).to eq(['kb/a/b.md: link has no target'])
    end

    it 'finds links in lists, tables, headings and reference definitions' do
      body = <<~MD
        ## [h](in-heading)

        - [l](in-list)

        | a | b |
        |---|---|
        | [t](in-table) | x |

        [r][1]

        [1]: in-reference
      MD

      expect(link_errors(body)).to match(
        ['in-heading', 'in-list', 'in-table', 'in-reference'].map { |target| include("link `#{target}`") },
      )
    end

    it 'ignores link syntax shown as code' do
      expect(link_errors('Write `[x](y)`.')).to eq([])
    end
  end

  describe 'images' do
    before do
      write('a/images/form.png', 'x')
      write('c/photo.jpg', 'x')
    end

    it 'accepts files in kb/ by relative path, including in a list' do
      write_entry('a/b.md', body: "![The form](images/form.png)\n\n1. Step\n\n   ![A photo](../c/photo.jpg)")

      expect(errors).to eq([])
    end

    [
      'images/missing.png',
      'images/form.PNG',
      '/kb/a/images/form.png',
      '../../kb/a/images/form.png',
      'https://example.com/form.png',
      'b.md',
    ].each do |target|
      it "rejects #{target}" do
        write_entry('a/b.md', body: "![x](#{target})")

        expect(errors).to eq(["kb/a/b.md: image `#{target}`: no image in kb/ has this path (use a path relative to the entry)"])
      end
    end

    it 'rejects an image with no description' do
      write_entry('a/b.md', body: '![](images/form.png)')

      expect(errors).to eq(["kb/a/b.md: image `images/form.png`: needs a description in the brackets, for readers who can't see it"])
    end

    it 'rejects an image with no path' do
      write_entry('a/b.md', body: '![x]()')

      expect(errors).to eq(['kb/a/b.md: image has no path'])
    end

    it 'ignores image syntax shown as code' do
      write_entry('a/b.md', body: 'Write `![x](y.png)`.')

      expect(errors).to eq([])
    end
  end

  describe 'callouts' do
    it 'accepts known types and ordinary quotes, and still checks links inside them' do
      write_entry('a/b.md', body: "> [!NOTE]\n> See [x](missing.md).\n\nText\n\n> [!WARNING]\n> Text\n\nText\n\n> A quote")

      expect(errors).to eq(['kb/a/b.md: link `missing.md`: no entry has this path'])
    end

    {
      "> [!TIP]\n> Text" => 'callout `[!TIP]`: unknown type (use NOTE, WARNING)',
      "> [!note]\n> Text" => 'callout `[!note]`: unknown type (use NOTE, WARNING)',
      '> [!NOTE] Text' => 'callout `[!NOTE]`: its text must start on the next line',
      '> [!NOTE]' => 'callout `[!NOTE]`: has no text',
    }.each do |body, problem|
      it "rejects #{body.inspect}" do
        write_entry('a/b.md', body: body)

        expect(errors).to eq(["kb/a/b.md: #{problem}"])
      end
    end

    misplaced = 'must start its own quote, with a blank line before it, and text between it and any earlier quote'
    {
      'right after another callout' => "> [!NOTE]\n> One\n\n> [!WARNING]\n> Two",
      'right after a list' => "- One\n- Two\n> [!WARNING]\n> Text",
      'inside a list item' => "- > [!WARNING]\n  > Text",
      'partway through a quote' => "> Text\n> [!WARNING]\n> Text",
    }.each do |place, body|
      it "rejects one #{place}" do
        write_entry('a/b.md', body: body)

        expect(errors).to eq(["kb/a/b.md: callout `[!WARNING]`: #{misplaced}"])
      end
    end

    it 'rejects the second of two with the same type and no text between them' do
      write_entry('a/b.md', body: "> [!NOTE]\n> One\n\n> [!NOTE]\n> Two")

      expect(errors).to eq(["kb/a/b.md: callout `[!NOTE]`: #{misplaced}"])
    end

    it 'accepts several with text between them, and one inside a quote' do
      write_entry('a/b.md', body: "> [!NOTE]\n> One\n\nText\n\n> [!NOTE]\n> Two\n\nText\n\n> > [!WARNING]\n> > Three")

      expect(errors).to eq([])
    end
  end

  describe 'unsupported markdown' do
    {
      'an inline HTML tag' => ['One<br>two', ['`<br>`: raw HTML is not supported']],
      'an HTML link' => ['<a href="missing.md">x</a>', ['`<a href="missing.md">`: raw HTML is not supported', '`</a>`: raw HTML is not supported']],
      'an HTML block' => ["<div>\nText\n</div>", ['`<div>`: raw HTML is not supported']],
      'a code fence' => ["```ruby\nputs 1\n```", ['code fences are not supported']],
      'a code fence with a blank line in it' => ["```\none\n\ntwo\n```", ['code fences are not supported']],
      'a code fence made of tildes' => ["~~~\none\n~~~", ['code fences are not supported']],
      'a bulleted list with no blank line before it' => ["Text:\n- One\n- Two", ['a list needs a blank line before it']],
      'a numbered list with no blank line before it' => ["Text:\n1. One\n2. Two", ['a list needs a blank line before it']],
      'a list right after a callout marker' => ["> [!NOTE]\n> - One", ['a list needs a blank line before it']],
      'a link whose reference is not defined' => ['See [x][nope].', ['link `[x][nope]`: its reference is not defined']],
    }.each do |name, (body, problems)|
      it "rejects #{name}" do
        write_entry('a/b.md', body: body)

        expect(errors).to match_array(problems.map { |problem| "kb/a/b.md: #{problem}" })
      end
    end

    {
      'the same syntax shown as inline code' => 'Write `<br>`, `[x][y]` or ```a```.',
      'a comparison' => 'When a < b and c > d.',
      'an address in angle brackets' => 'See <https://example.com>.',
      'a nested list' => "Text:\n\n- One\n    - Two\n    - Three\n- Four",
      'a wrapped line that starts with a number' => "It changed in\n2024. Nothing else did.",
      'a callout with a list after a blank line' => "> [!NOTE]\n> Text\n>\n> - One",
    }.each do |name, body|
      it "accepts #{name}" do
        write_entry('a/b.md', body: body)

        expect(errors).to eq([])
      end
    end
  end
end
