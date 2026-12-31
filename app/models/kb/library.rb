###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

# The one place the Warehouse and HMIS read help entries from.
#
# The files in kb/ are parsed once per process, or once per instance when code reloading is on, so use a
# new instance per request to see edits in development. Callers must not modify entries, because requests
# share their strings and arrays.
class Kb::Library
  DEFAULT_ROOT = Rails.root.join('kb')

  # Every parsed file, including each index.md, by its path inside `root`. Kept for the life of the process
  # when code reloading is off, because kb/ only changes on deploy. Any other root is always read again.
  def self.files(root)
    return read_files(root) unless cacheable?(root)

    @files ||= read_files(root)
  end

  # The path of every image inside `root`. Kept for as long as `files` is.
  def self.image_paths(root)
    return find_image_paths(root) unless cacheable?(root)

    @image_paths ||= find_image_paths(root)
  end

  def self.cacheable?(root)
    root == DEFAULT_ROOT && !Rails.application.config.reloading_enabled?
  end
  private_class_method :cacheable?

  def self.read_files(root)
    paths = Dir.glob('**/*.md', base: root).sort
    files_by_path = paths.to_h do |path|
      [path, Kb::EntryFile.read(root, path)]
    rescue Kb::EntryFile::ParseError => e
      raise Kb::EntryFile::ParseError, "#{path}: #{e.message}"
    end
    files_by_path.freeze
  end
  private_class_method :read_files

  def self.find_image_paths(root)
    paths = Dir.glob('**/*', base: root).sort
    paths.select { |path| Kb::EntryImage.image_path?(path) }.to_set.freeze
  end
  private_class_method :find_image_paths

  # `portal` is the app the reader is in, such as 'warehouse'. Kb::Visibility uses it to decide what to list.
  def initialize(portal:, root: DEFAULT_ROOT)
    @visibility = Kb::Visibility.new(portal: portal)
    @root = root
  end

  # Every entry, sorted by slug, including those the app doesn't list
  def all
    @all ||= begin
      entry_files = files.reject { |path, _file| Kb::EntryFile.index?(path) }
      entry_files.values.map(&:to_entry)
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

  # The path inside kb/ of every image, for Kb::EntryImage.resolve
  def image_paths
    @image_paths ||= self.class.image_paths(@root)
  end

  # The file to serve for an image's path inside kb/, or nil if there is no such image. Safe to call with
  # a path from a request, because only the paths of known images match.
  def find_image(path)
    Pathname(@root).join(path) if image_paths.include?(path)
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

  # Kept per instance too, so that a request reads the folder once even when the class doesn't cache it
  def files
    @files ||= self.class.files(@root)
  end

  # The frontmatter of each index.md, by its folder's path
  def index_fields
    @index_fields ||= begin
      index_files = files.select { |path, _file| Kb::EntryFile.index?(path) }
      index_files.to_h { |path, file| [File.dirname(path), file.frontmatter] }
    end
  end
end
