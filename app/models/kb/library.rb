###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

# The one place the Warehouse and HMIS read help entries from.
#
# Entries are parsed once per instance, so use a new instance per request.
class Kb::Library
  DEFAULT_ROOT = Rails.root.join('kb')

  # `portal` is the app the reader is in, such as 'warehouse'. Kb::Visibility uses it to decide what to list.
  def initialize(portal:, root: DEFAULT_ROOT)
    @visibility = Kb::Visibility.new(portal: portal)
    @root = root
  end

  # Every entry, sorted by slug, including those the app doesn't list
  def all
    @all ||= begin
      entry_paths = paths.reject { |path| Kb::EntryFile.index?(path) }
      entry_paths.map { |path| read(path).to_entry }
    end
  end

  # The entries to show when browsing, sorted by slug. Worked out on every call, because features can be
  # turned on or off while the app runs.
  def listed
    all.select { |entry| @visibility.listed?(entry) }
  end

  # The top-level categories that lead to a listed entry, in the order to show them
  def categories
    Kb::Category.tree(listed, index_fields: index_fields)
  end

  # The top-level category for a folder path, or nil if there is none or it has no listed entry. A
  # subfolder's path finds nothing.
  def find_category(path)
    categories.find { |category| category.slug == path }
  end

  # Every entry's slug, including those the app doesn't list
  def slugs
    all.map(&:slug)
  end

  # Returns the entry even when the app doesn't list it. Its required features may be off; check `available?`.
  def find_by_slug(slug)
    all.find { |entry| entry.slug == slug }
  end

  # Only listed entries. Checks the topic first, to look up features only for the entries that match.
  def for_topic(topic)
    all.select { |entry| entry.topics.include?(topic) && @visibility.listed?(entry) }
  end

  # Entries for the first topic, then the second, and so on. An entry that covers several topics is
  # returned once, at its first. Only listed entries.
  def for_topics(topics)
    entries = topics.flat_map { |topic| for_topic(topic) }
    entries.uniq(&:slug)
  end

  # Entries matching what a user typed, best match first. Only listed entries.
  def search(query)
    Kb::EntrySearch.new(listed).results(query)
  end

  private

  def paths
    @paths ||= Dir.glob('**/*.md', base: @root).sort
  end

  def read(path)
    Kb::EntryFile.read(@root, path)
  rescue Kb::EntryFile::ParseError => e
    raise Kb::EntryFile::ParseError, "#{path}: #{e.message}"
  end

  # The frontmatter of each index.md, by its folder's path
  def index_fields
    @index_fields ||= begin
      index_paths = paths.select { |path| Kb::EntryFile.index?(path) }
      index_paths.to_h { |path| [File.dirname(path), read(path).frontmatter] }
    end
  end
end
