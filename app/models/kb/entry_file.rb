###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

# bin/doc_sources reads the same files without Rails, so both must agree on what frontmatter is.
require Rails.root.join('lib/doc_sources').to_s

# A markdown file in kb/, split into frontmatter and body. It holds either an entry or, when it is named
# index.md, the title and summary of the folder it is in. Its field values are not validated; see
# Kb::ContentValidator. Both formats are described in docs/features/warehouse/kb.md.
class Kb::EntryFile
  class ParseError < StandardError; end

  INDEX_NAME = 'index.md'

  attr_reader :slug, :frontmatter, :body

  # Whether the file describes its folder instead of holding an entry
  def self.index?(relative_path)
    File.basename(relative_path) == INDEX_NAME
  end

  def self.read(root, relative_path)
    text = File.read(File.join(root, relative_path), encoding: 'UTF-8')
    raise ParseError, 'file is not valid UTF-8' unless text.valid_encoding?

    match = text.match(DocSources::FRONTMATTER)
    raise ParseError, 'must start with frontmatter between two `---` lines' unless match

    new(
      slug: relative_path.delete_suffix('.md'),
      frontmatter: parse_frontmatter(match[1]),
      body: match.post_match.strip,
    )
  end

  def self.parse_frontmatter(yaml)
    frontmatter = YAML.safe_load(yaml)
    raise ParseError, 'frontmatter must be a mapping of fields to values' unless frontmatter.is_a?(Hash)

    repeated = repeated_fields(yaml)
    raise ParseError, "frontmatter repeats #{repeated.map { |field| "`#{field}`" }.join(', ')}" if repeated.any?

    frontmatter
  rescue Psych::SyntaxError => e
    # The frontmatter starts on the file's second line
    raise ParseError, "frontmatter is not valid YAML at line #{e.line + 1}: #{e.problem} (quoting the value may fix it)"
  rescue Psych::Exception => e
    raise ParseError, "frontmatter has a value that can't be read: #{e.message} (quoting the value may fix it)"
  end
  private_class_method :parse_frontmatter

  # YAML.safe_load keeps the last of any repeated fields and silently drops the others.
  def self.repeated_fields(yaml)
    mapping = YAML.parse(yaml).root
    key_nodes = mapping.children.each_slice(2).map(&:first)
    fields = key_nodes.grep(Psych::Nodes::Scalar).map(&:value)
    fields.tally.select { |_field, count| count > 1 }.keys
  end
  private_class_method :repeated_fields

  def initialize(slug:, frontmatter:, body:)
    @slug = slug
    @frontmatter = frontmatter
    @body = body
  end

  def to_entry
    Kb::Entry.new(
      slug: slug,
      title: frontmatter['title'],
      summary: frontmatter['summary'],
      body: body,
      portals: Array(frontmatter['portals']),
      requires_features: Array(frontmatter['requires_features']),
      topics: Array(frontmatter['topics']),
      search_terms: Array(frontmatter['search_terms']),
    )
  end
end
