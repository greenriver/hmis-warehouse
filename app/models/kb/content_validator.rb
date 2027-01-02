###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

# Checks every file in kb/ against the format in docs/features/warehouse/kb.md.
class Kb::ContentValidator
  TEXT_FIELDS = ['title', 'summary'].freeze
  LIST_FIELDS = ['portals', 'requires_features', 'topics', 'sources'].freeze
  REQUIRED_FIELDS = [*TEXT_FIELDS, 'portals'].freeze
  # The only fields an index.md can have. `position` is for top-level folders.
  POSITION_FIELD = 'position'
  INDEX_FIELDS = [*TEXT_FIELDS, POSITION_FIELD].freeze
  NAME_FORMAT = /\A[a-z0-9-]+\z/

  # List markers at the start of a line, which a quote or fence can follow
  LIST_PREFIX = /^[ \t]*(?:(?:[-*+]|\d+\.)[ \t]+)*/
  CALLOUT_MARKER = /#{LIST_PREFIX}(?:>[ \t]*)+\[!([^\]\n]*)\]/
  # Backticks that close on the same line are inline code, not a fence
  CODE_FENCE = /#{LIST_PREFIX}(?:>[ \t]*)*(?:`{3,}[^`\n]*|~{3,}[^~\n]*)$/
  # A list item on a later line of a paragraph. Of numbered items, only `1.` counts, because other numbers
  # can start a line of ordinary wrapped text.
  LIST_ITEM_IN_PARAGRAPH = /\n[ \t]*(?:[-*+]|1\.)[ \t]+\S/
  # `[text][reference]` that is still there after rendering, because nothing defines the reference
  UNDEFINED_REFERENCE = /\[[^\[\]\n]+\]\[[^\[\]\n]*\]/

  # `file` is nil when the file can't be parsed, and `error` says why
  ParseResult = Struct.new(:file, :error, keyword_init: true)

  # An image in an entry's body. `target` is the path as written, and `description` is the text in brackets.
  Image = Struct.new(:target, :description, keyword_init: true)

  # Collects the parts of an entry's body to check. SafeUserMarkdown leaves links it considers unsafe as plain
  # text, which includes relative links, so they can't be found in its output.
  class ContentCollector < Redcarpet::Render::HTML
    attr_reader :links, :images, :callouts, :html_tags, :paragraphs

    def initialize(...)
      super
      @links = []
      @images = []
      @callouts = []
      @html_tags = []
      @paragraphs = []
    end

    def link(target, _title, content)
      @links << target.to_s
      content.to_s
    end

    def block_quote(quote)
      @callouts << Kb::Callout.parse(quote.to_s)
      quote.to_s
    end

    def image(target, _title, alt_text)
      @images << Image.new(target: target.to_s, description: alt_text.to_s)
      ''
    end

    def raw_html(html)
      @html_tags << html.to_s
      ''
    end

    def block_html(html)
      @html_tags << html.to_s
      ''
    end

    def paragraph(text)
      @paragraphs << text.to_s
      "<p>#{text}</p>\n"
    end

    # Leaves out the code, so that markdown shown as an example isn't checked
    def codespan(_code)
      '<code></code>'
    end
  end

  def initialize(root: Kb::Library::DEFAULT_ROOT)
    @root = Pathname(root)
  end

  # One message per problem, each starting with the path of the file or folder
  def errors
    problems = paths.flat_map do |path|
      file_errors(path).uniq.map { |problem| "#{path}: #{problem}" }
    end
    problems += folders_without_index.map { |folder| "#{folder}: has no #{Kb::EntryFile::INDEX_NAME}" }
    problems.map { |problem| "#{@root.basename}/#{problem}" }
  end

  private

  def paths
    @paths ||= Dir.glob('**/*', base: @root).sort.select { |path| @root.join(path).file? }
  end

  def file_errors(path)
    return name_errors(path) if Kb::EntryImage.image_path?(path)
    return ["only .md files and images (#{image_extensions}, in lowercase) are supported"] unless path.end_with?('.md')

    path_errors(path) + content_errors(path)
  end

  def image_extensions
    Kb::EntryImage::CONTENT_TYPES.keys.join(', ')
  end

  # Checks the name of the file, without its extension, and of each folder it is in
  def name_errors(path)
    names = path.delete_suffix(File.extname(path)).split('/')
    bad_names = names.grep_v(NAME_FORMAT)
    bad_names.map { |bad_name| "name `#{bad_name}` can use only lowercase letters, numbers and hyphens" }
  end

  def path_errors(path)
    slug = path.delete_suffix('.md')

    errors = name_errors(path)
    errors << 'must be in a folder, not directly in kb/' unless slug.include?('/')
    errors << "has the same path as the category `#{slug}/`" if folder_paths.include?(slug)
    errors
  end

  def content_errors(path)
    result = parse_results.fetch(path)
    return [result.error] if result.error

    file = result.file
    return index_errors(path, file) if Kb::EntryFile.index?(path)

    errors = frontmatter_errors(file.frontmatter)
    errors << 'has no body' if file.body.blank?
    errors + body_errors(file)
  end

  def index_errors(path, file)
    frontmatter = file.frontmatter
    errors = field_name_errors(frontmatter, allowed: INDEX_FIELDS, required: TEXT_FIELDS) +
      text_type_errors(frontmatter) +
      position_errors(path, frontmatter)
    errors << 'cannot have a body (put the text in an entry)' if file.body.present?
    errors
  end

  def position_errors(path, frontmatter)
    has_position = frontmatter.key?(POSITION_FIELD)
    unless top_level_index?(path)
      return [] unless has_position

      return ["`#{POSITION_FIELD}` is only for top-level folders"]
    end
    return ["missing required field `#{POSITION_FIELD}`"] unless has_position

    position = frontmatter[POSITION_FIELD]
    return ["`#{POSITION_FIELD}` must be a positive whole number"] unless valid_position?(position)

    other_paths = index_paths_by_position.fetch(position) - [path]
    other_paths.map { |other_path| "`#{POSITION_FIELD}` #{position} is also used by #{@root.basename}/#{other_path}" }
  end

  def valid_position?(value)
    value.is_a?(Integer) && value.positive?
  end

  # Whether the file is the index.md of a folder directly in kb/
  def top_level_index?(path)
    Kb::EntryFile.index?(path) && path.count('/') == 1
  end

  # Paths of the top-level index.md files that use each valid position
  def index_paths_by_position
    @index_paths_by_position ||= begin
      files_by_path = parse_results.transform_values(&:file).compact
      top_level_files = files_by_path.select { |path, _file| top_level_index?(path) }
      positions_by_path = top_level_files.transform_values { |file| file.frontmatter[POSITION_FIELD] }
      valid_positions = positions_by_path.select { |_path, position| valid_position?(position) }
      valid_positions.keys.group_by { |path| valid_positions[path] }
    end
  end

  # Top-level folders that hold a .md file at any depth but have no index.md of their own
  def folders_without_index
    top_level_folders = folder_paths.reject { |folder| folder.include?('/') }
    top_level_folders.reject { |folder| parse_results.key?("#{folder}/#{Kb::EntryFile::INDEX_NAME}") }
  end

  # ParseResult for each .md file, by path
  def parse_results
    @parse_results ||= paths.grep(/\.md\z/).index_with do |path|
      ParseResult.new(file: Kb::EntryFile.read(@root, path))
    rescue Kb::EntryFile::ParseError => e
      ParseResult.new(error: e.message)
    end
  end

  def frontmatter_errors(frontmatter)
    field_name_errors(frontmatter, allowed: TEXT_FIELDS + LIST_FIELDS, required: REQUIRED_FIELDS) +
      text_type_errors(frontmatter) +
      list_type_errors(frontmatter) +
      portal_errors(frontmatter) +
      feature_errors(frontmatter) +
      topic_errors(frontmatter)
  end

  def field_name_errors(frontmatter, allowed:, required:)
    unknown_fields = frontmatter.keys - allowed
    missing_fields = required - frontmatter.keys

    unknown_fields.map { |field| "unknown field `#{field}`" } +
      missing_fields.map { |field| "missing required field `#{field}`" }
  end

  def text_type_errors(frontmatter)
    text_fields = TEXT_FIELDS & frontmatter.keys
    invalid_fields = text_fields.reject { |field| text?(frontmatter[field]) }
    invalid_fields.map { |field| "`#{field}` must be text, and not blank" }
  end

  def list_type_errors(frontmatter)
    list_fields = LIST_FIELDS & frontmatter.keys
    invalid_fields = list_fields.reject { |field| text_list?(frontmatter[field]) }
    invalid_fields.map { |field| "`#{field}` must be a non-empty list of text values" }
  end

  def portal_errors(frontmatter)
    known_portals = Kb::Entry::PORTALS
    unknown_portals = valid_list(frontmatter, 'portals') - known_portals
    unknown_portals.map { |portal| "unknown portal `#{portal}` in `portals` (use #{known_portals.join(', ')})" }
  end

  def feature_errors(frontmatter)
    known_features = Kb::InstallationFeatures.names
    unknown_features = valid_list(frontmatter, 'requires_features') - known_features
    unknown_features.map { |feature| "unknown feature `#{feature}` in `requires_features` (use #{known_features.join(', ')})" }
  end

  def topic_errors(frontmatter)
    invalid_topics = valid_list(frontmatter, 'topics').grep_v(NAME_FORMAT)
    invalid_topics.map { |topic| "topic `#{topic}` can use only lowercase letters, numbers and hyphens" }
  end

  # Empty when the field isn't a list of text, which list_type_errors reports, so one mistake gives one error
  def valid_list(frontmatter, field)
    value = frontmatter[field]
    text_list?(value) ? value : []
  end

  def text?(value)
    value.is_a?(String) && value.present?
  end

  def text_list?(value)
    value.is_a?(Array) && value.any? && value.all? { |item| text?(item) }
  end

  def body_errors(file)
    collector = ContentCollector.new(escape_html: true)
    markdown = Redcarpet::Markdown.new(collector, SafeUserMarkdown::MARKDOWN_EXTENSIONS)
    html = markdown.render(file.body)

    callout_errors = collector.callouts.compact.filter_map(&:error)
    entry = file.to_entry
    image_errors = collector.images.flat_map { |image| errors_for_image(image, entry) }
    link_errors = collector.links.filter_map { |target| link_error(target, entry) }
    link_errors +
      image_errors +
      callout_errors +
      misplaced_callout_errors(file.body, collector.callouts.compact) +
      unsupported_markdown_errors(file.body, collector) +
      undefined_reference_errors(html)
  end

  # Markers that don't start a quote once rendered, so they show as text. Two callouts with only a blank
  # line between them are one quote to Redcarpet, and a quote with no blank line after a list is part of the list.
  def misplaced_callout_errors(body, callouts)
    misplaced_types = body.scan(CALLOUT_MARKER).flatten
    callouts.each do |callout|
      index = misplaced_types.index(callout.type)
      misplaced_types.delete_at(index) if index
    end
    misplaced_types.map { |type| "callout `[!#{type}]`: must start its own quote, with a blank line before it, and text between it and any earlier quote" }
  end

  def unsupported_markdown_errors(body, collector)
    errors = collector.html_tags.map { |html| "`#{html.lines.first.strip}`: raw HTML is not supported" }
    errors << 'code fences are not supported' if body.match?(CODE_FENCE)
    errors << 'a list needs a blank line before it' if collector.paragraphs.any?(LIST_ITEM_IN_PARAGRAPH)
    errors
  end

  def undefined_reference_errors(html)
    html.scan(UNDEFINED_REFERENCE).map { |link| "link `#{CGI.unescapeHTML(link)}`: its reference is not defined" }
  end

  def errors_for_image(image, entry)
    return ['image has no path'] if image.target.blank?

    image_path = Kb::EntryImage.resolve(image.target, from_slug: entry.slug, image_paths: image_paths)
    errors = []
    errors << "image `#{image.target}`: no image in #{@root.basename}/ has this path (use a path relative to the entry)" unless image_path
    errors << "image `#{image.target}`: needs a description in the brackets, for readers who can't see it" if image.description.blank?
    errors
  end

  def link_error(target, entry)
    return if Kb::EntryLink.external?(target)
    return 'link has no target' if target.blank?
    return "link `#{target}`: links to headings are not supported" if target.include?('#')
    return warehouse_page_error(target, entry) if Kb::EntryLink.warehouse_page_path?(target)
    return "link `#{target}`: must be an external URL, a relative path to an entry's .md file, or a warehouse page such as /clients" unless Kb::EntryLink.relative_entry_path?(target)

    "link `#{target}`: no entry has this path" unless Kb::EntryLink.resolve(target, from_slug: entry.slug, slugs: slugs)
  end

  # An entry with no portals already has an error for that, so only its path is checked
  def warehouse_page_error(target, entry)
    return "link `#{target}`: only entries whose `portals` is just `warehouse` can link to warehouse pages" if entry.portals.any? && !entry.warehouse_only?

    "link `#{target}`: no warehouse page has this path (paths with a record ID are not supported)" unless warehouse_page?(target)
  end

  # Whether the path opens a page without filling in any part of the route, such as an ID. Redirects don't
  # match, and neither do routes with a fixed format, which return data or a file.
  def warehouse_page?(path)
    params = Rails.application.routes.recognize_path(path, method: :get)
    return false if params.key?(:format)

    fixed_route_params.include?(params) && action_exists?(params)
  rescue ActionController::RoutingError
    false
  end

  # What each route sets by itself. A path that matches a route with an ID has a param that isn't in here.
  def fixed_route_params
    @fixed_route_params ||= Rails.application.routes.routes.to_set(&:defaults)
  end

  # A route can name an action that its controller has no method or template for
  def action_exists?(params)
    controller_class = "#{params[:controller]}_controller".camelize.constantize
    controller_class.new.available_action?(params[:action])
  end

  # The slugs that links can point to, which leaves out index.md files. From file names, so a link to an
  # entry that fails to parse isn't reported as broken too.
  def slugs
    @slugs ||= begin
      entry_paths = parse_results.keys.reject { |path| Kb::EntryFile.index?(path) }
      entry_paths.to_set { |path| path.delete_suffix('.md') }
    end
  end

  # The paths that entries can show images from
  def image_paths
    @image_paths ||= paths.select { |path| Kb::EntryImage.image_path?(path) }.to_set
  end

  # The path of every folder that contains a .md file, directly or in a subfolder
  def folder_paths
    @folder_paths ||= parse_results.keys.flat_map do |path|
      folders = path.split('/')[...-1]
      folders.each_index.map { |index| folders.first(index + 1).join('/') }
    end.to_set
  end
end
