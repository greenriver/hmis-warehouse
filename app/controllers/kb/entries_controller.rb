###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

# Help pages, readable by any logged-in user whatever their permissions.
# @see docs/features/warehouse/kb.md
class Kb::EntriesController < ApplicationControllerV2
  authorize_with { current_user.present? }

  # Lists the categories, or search results when there is a query
  def index
    library = Kb::Library.new(portal: Kb::Entry::WAREHOUSE_PORTAL)
    @query = params[:q].to_s.strip
    if @query.present?
      @results = library.search(@query)
      return
    end

    @categories = library.categories
  end

  # Shows an entry or a top-level category. Any entry opens, including those the warehouse doesn't list,
  # and one whose required features are off has a note. A category needs a listed entry to have a page.
  def show
    library = Kb::Library.new(portal: Kb::Entry::WAREHOUSE_PORTAL)
    @entry = library.find_by_slug(params[:slug])
    unless @entry
      @category = library.find_category(params[:slug])
      raise ActiveRecord::RecordNotFound unless @category

      render :category
      return
    end

    @body_html = Kb::EntryMarkdown.render(
      @entry,
      slugs: library.slugs,
      image_paths: library.image_paths,
      portal: Kb::Entry::WAREHOUSE_PORTAL,
    )
  end

  # Serves an image from kb/. ApplicationController leaves actions with this name out of the activity log.
  def image
    library = Kb::Library.new(portal: Kb::Entry::WAREHOUSE_PORTAL)
    image_file = library.find_image(params[:path])
    raise ActiveRecord::RecordNotFound unless image_file

    send_file(
      image_file,
      type: Kb::EntryImage.content_type(params[:path]),
      disposition: 'inline',
    )
  end
end
