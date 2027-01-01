###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

# A highlighted note in a help entry, written with GitHub's syntax: a quote whose first line is a marker.
#
#   > [!WARNING]
#   > This can't be undone.
#
# Shared by the validator and every app that renders entries.
class Kb::Callout
  TYPES = ['NOTE', 'WARNING'].freeze
  # The marker, then anything else on its line, at the start of the quote's rendered first paragraph
  MARKER_LINE = /\A\s*<p>\[!([^\]\n]*)\](.*?)(<\/p>|\n)/

  # The marker in an entry's markdown, with the `>` before it
  MARKDOWN_MARKER = /^([ \t]*>[ \t]*)\[![^\]\n]*\]/

  attr_reader :type, :content_html

  # The markdown without its callout markers, so that searching for "note" doesn't find every callout
  def self.strip_markers(markdown)
    markdown.gsub(MARKDOWN_MARKER, '\1')
  end

  # `quote_html` is the rendered inside of a quote. Returns nil for an ordinary quote.
  def self.parse(quote_html)
    match = quote_html.match(MARKER_LINE)
    return unless match

    type, rest_of_line, line_end = match.captures
    paragraph_continues = line_end == "\n"
    content_html = paragraph_continues ? "<p>#{match.post_match}" : match.post_match
    new(type: type, rest_of_line: rest_of_line, content_html: content_html)
  end

  def initialize(type:, rest_of_line:, content_html:)
    @type = type
    @rest_of_line = rest_of_line
    @content_html = content_html
  end

  def label
    type.capitalize
  end

  # Nil when the callout can be shown. GitHub shows an invalid one as an ordinary quote, and so do we.
  def error
    return "callout `[!#{type}]`: unknown type (use #{TYPES.join(', ')})" unless TYPES.include?(type)
    return "callout `[!#{type}]`: its text must start on the next line" if @rest_of_line.present?

    "callout `[!#{type}]`: has no text" if content_html.blank?
  end
end
