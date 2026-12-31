###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

module Hmis
  # Serves the images in knowledge base entries. Like the entries, any signed-in user can see them.
  # @see docs/features/warehouse/kb.md
  class KbImagesController < Hmis::BaseController
    before_action :attach_data_source_id

    def show
      library = ::Kb::Library.new(portal: ::Kb::Entry::HMIS_PORTAL)
      image_file = library.find_image(params[:path])
      return head(:not_found) unless image_file

      send_file(
        image_file,
        type: ::Kb::EntryImage.content_type(params[:path]),
        disposition: 'inline',
      )
    end
  end
end
