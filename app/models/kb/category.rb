###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

# A folder in kb/, with the entries directly in it and its subfolders.
class Kb::Category
  attr_reader :folders, :entries, :subcategories, :summary, :position

  # Top-level categories for the given entries. Only folders that lead to one of these entries appear,
  # so filter the entries first to hide the rest.
  #
  # `index_fields` holds the frontmatter of each folder's index.md, by folder path. Folders with a
  # `position` come first, in that order, and the rest sort by name.
  def self.tree(entries, index_fields:, depth: 0)
    nested_entries = entries.select { |entry| entry.folders.size > depth }
    entries_by_folders = nested_entries.group_by { |entry| entry.folders.first(depth + 1) }

    categories = entries_by_folders.map do |folders, folder_entries|
      fields = index_fields.fetch(folders.join('/'), {})
      new(
        folders: folders,
        entries: folder_entries.select { |entry| entry.folders == folders },
        subcategories: tree(folder_entries, index_fields: index_fields, depth: depth + 1),
        title: fields['title'],
        summary: fields['summary'],
        position: fields['position'],
      )
    end
    categories.sort_by { |category| [category.position || Float::INFINITY, category.name.downcase] }
  end

  def initialize(folders:, entries:, subcategories:, title: nil, summary: nil, position: nil)
    @folders = folders
    @entries = entries
    @subcategories = subcategories
    @title = title
    @summary = summary
    @position = position
  end

  # The folder's path in kb/
  def slug
    folders.join('/')
  end

  # The title in the folder's index.md, or one made from the folder name when it has none
  def name
    @title || folders.last.tr('-', ' ').humanize
  end
end
