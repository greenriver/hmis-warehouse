###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

# Renders a help entry's body as HTML for the Warehouse or HMIS. It works like SafeUserMarkdown, except
# that relative links to other entries become links to their /kb pages, a path both apps use, and relative
# paths to images in kb/ become the URLs that serve them. Other images show as text. Links to
# warehouse pages work only in the Warehouse, from warehouse-only entries. Elsewhere they show as their text.
class Kb::EntryMarkdown
  class Renderer < Redcarpet::Render::HTML
    def initialize(from_slug:, slugs:, image_paths:, portal:, allow_warehouse_pages:)
      super(SafeUserMarkdown::ESCAPE_RENDER_OPTIONS)
      @from_slug = from_slug
      @slugs = slugs
      @image_paths = image_paths
      @portal = portal
      @allow_warehouse_pages = allow_warehouse_pages
    end

    # Redcarpet doesn't apply safe_links_only to links handled here, so this must allow only known-safe
    # targets. Returning nil leaves the link's markdown as text.
    def link(target, title, content)
      target = target.to_s
      # Redcarpet has already escaped the content
      link_text = content.to_s.html_safe
      return link_text if Kb::EntryLink.warehouse_page_path?(target) && !@allow_warehouse_pages

      url = url_for_target(target)
      return unless url

      ActionController::Base.helpers.link_to(link_text, url, title: title.presence)
    end

    # Only shows images that are files in kb/. Returning nil shows the description and path as text.
    def image(target, title, alt_text)
      image_path = Kb::EntryImage.resolve(target.to_s, from_slug: @from_slug, image_paths: @image_paths)
      return unless image_path

      # Redcarpet doesn't escape the alt text or title, but the tag helper does
      ActionController::Base.helpers.tag.img(
        src: url_for_image(image_path),
        alt: alt_text.to_s,
        title: title.presence,
      )
    end

    # Adds the class that Bootstrap needs to style a table
    def table(header, body)
      %(<table class="table"><thead>#{header}</thead><tbody>#{body}</tbody></table>\n)
    end

    # A quote that starts with a marker such as [!NOTE] is a callout. The quote is already rendered, so
    # its text is escaped.
    def block_quote(quote)
      callout = Kb::Callout.parse(quote.to_s)
      return "<blockquote>\n#{quote}</blockquote>\n" if callout.nil? || callout.error

      <<~HTML
        <div class="kb-callout kb-callout--#{callout.type.downcase}" role="note">
        <p class="kb-callout__label">#{callout.label}</p>
        #{callout.content_html}</div>
      HTML
    end

    private

    # Each app serves images itself, because HMIS users may not have a warehouse login
    def url_for_image(image_path)
      url_helpers = Rails.application.routes.url_helpers
      return url_helpers.hmis_kb_image_path(image_path) if @portal == Kb::Entry::HMIS_PORTAL

      url_helpers.kb_image_path(image_path)
    end

    def url_for_target(target)
      return target if Kb::EntryLink.external?(target)
      return target if Kb::EntryLink.warehouse_page_path?(target)

      slug = Kb::EntryLink.resolve(target, from_slug: @from_slug, slugs: @slugs)
      Rails.application.routes.url_helpers.kb_entry_path(slug) if slug
    end
  end

  # `slugs` are those of every entry, including unavailable ones, which still have a page.
  # `image_paths` are those of every image in kb/, from Kb::Library.
  # `portal` is the app the reader is in. HMIS users may not have a warehouse login, so HMIS never links
  # to warehouse pages.
  def self.render(entry, slugs:, image_paths:, portal:)
    in_warehouse = portal == Kb::Entry::WAREHOUSE_PORTAL
    renderer = Renderer.new(
      from_slug: entry.slug,
      slugs: slugs,
      image_paths: image_paths,
      portal: portal,
      allow_warehouse_pages: in_warehouse && entry.warehouse_only?,
    )
    markdown = Redcarpet::Markdown.new(renderer, SafeUserMarkdown::MARKDOWN_EXTENSIONS)
    markdown.render(entry.body).html_safe
  end
end
