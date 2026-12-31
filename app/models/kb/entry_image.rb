###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

# The rules for images in help entries, shared by the validator and every app that renders entries.
# Images are files in kb/, next to the entries that show them, which refer to them by relative file path:
#
#   ![The exit form](images/exit-form.png)
#
# The relative path also makes them show when browsing the repo on GitHub.
module Kb::EntryImage
  # SVG is left out because it can contain scripts, which run when the file is opened directly.
  CONTENT_TYPES = {
    '.gif' => 'image/gif',
    '.jpeg' => 'image/jpeg',
    '.jpg' => 'image/jpeg',
    '.png' => 'image/png',
    '.webp' => 'image/webp',
  }.freeze

  # Whether the path has a supported extension, which must be lowercase
  def self.image_path?(path)
    CONTENT_TYPES.key?(File.extname(path))
  end

  def self.content_type(path)
    CONTENT_TYPES.fetch(File.extname(path))
  end

  # The path inside kb/ of the image that `target` points to from the entry `from_slug`, or nil if none
  # of `image_paths` matches.
  def self.resolve(target, from_slug:, image_paths:)
    return if target.start_with?('/')

    folder = Pathname(from_slug).dirname
    # A path that leaves kb/ keeps its leading `..`, so it never matches an image
    image_path = Pathname("#{folder}/#{target}").cleanpath.to_s
    image_path if image_paths.include?(image_path)
  end
end
