###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

# The rules for links in help entries, shared by the validator and every app that renders entries.
# Entries link to each other by relative file path, such as `../clients/duplicate-clients.md`, and to
# warehouse pages by absolute path, such as `/admin/roles`.
module Kb::EntryLink
  EXTERNAL_LINK = /\A(https?:\/\/|ftp:\/\/|mailto:)/i
  # A plain path with no host, query or extension. Leaves out the knowledge base's own pages, which are
  # linked to by file path.
  WAREHOUSE_PAGE_PATH = /\A(?!\/kb(\/|\z))(\/[a-z0-9_-]+)+\z/

  def self.external?(target)
    target.match?(EXTERNAL_LINK)
  end

  # Whether the target is written as a warehouse page. Kb::ContentValidator checks that the page exists.
  def self.warehouse_page_path?(target)
    target.match?(WAREHOUSE_PAGE_PATH)
  end

  def self.relative_entry_path?(target)
    target.end_with?('.md') && !target.start_with?('/')
  end

  # The slug of the entry that `target` points to from the entry `from_slug`, or nil if none of
  # `slugs` matches.
  def self.resolve(target, from_slug:, slugs:)
    return unless relative_entry_path?(target)

    folder = Pathname(from_slug).dirname
    # A path that leaves kb/ keeps its leading `..`, so it never matches a slug
    target_path = Pathname("#{folder}/#{target}").cleanpath.to_s
    target_slug = target_path.delete_suffix('.md')
    target_slug if slugs.include?(target_slug)
  end
end
