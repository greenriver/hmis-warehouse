###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

# Removes SSNs, dates without a time, URL query strings and database row values from free text such
# as exception messages, and the terms the caller passes.
class SentryTextFilter
  MASK = '[FILTERED]'
  MIN_TERM_LENGTH = 3
  MAX_TERM_LENGTH = 200
  MAX_TERMS = 500

  # Matched before the terms, so that a class name stays whole
  NAMESPACED_CONSTANT = /\b[A-Z]\w*(?:::[A-Z]\w*)+/

  URL_WITH_QUERY = /((?:\b[a-z][a-z\d+.-]{0,20}:\/\/|(?<![\w\/.])\/)[^\s?#]*+)[?#]\S*/i
  # The query of a value that is only a URL can hold unescaped spaces
  LEADING_URL_WITH_QUERY = /\A((?:[a-z][a-z\d+.-]{0,20}:\/)?\/[^\s?#]*+)[?#].*\z/im

  # The boundaries leave UUIDs, fractions of a second and generated names alone
  SSN = /(?<![\w.-])(?:\d{3}([-. ])\d{2}\1\d{4}|\d{9})(?![\w-])/

  MIDNIGHT = /[T ]00:00(?::00(?:\.0+)?)?(?: ?(?:Z|UTC))?(?: ?[+-]\d{2}:?\d{2})?(?![\d:]|\.\d)/
  DATE_ONLY = /(?:#{MIDNIGHT}|(?![\w-]|[T ]\d{1,2}:\d{2}))/
  DATES = [
    /(?<![\w-])\d{4}-\d{2}-\d{2}#{DATE_ONLY}/,
    # Not part of a path, such as exports/2026/12/24/clients.csv, but can be the end of a range
    /(?:(?<=\.\.)|(?<![\w\/.-]))\d{4}\/\d{1,2}\/\d{1,2}#{DATE_ONLY}(?!\/)/,
    /(?<![\w\/-])\d{1,2}([\/-])\d{1,2}\1\d{4}#{DATE_ONLY}/,
    /\b(?:Mon|Tue|Wed|Thu|Fri|Sat|Sun), \d{1,2} [A-Z][a-z]{2} \d{4}#{DATE_ONLY}/,
    # The default format in config/initializers/time.rb
    /\b(?:Jan|Feb|Mar|Apr|May|Jun|Jul|Aug|Sep|Oct|Nov|Dec) {1,2}\d{1,2}, \d{4}(?: 12:00 am\b|(?!\w| {1,2}\d{1,2}:\d{2}))/,
  ].freeze

  POSTGRES_ERROR = /PG::|\bERROR: {2}/
  POSTGRES_SECTIONS = /\b(?:DETAIL|HINT|CONTEXT|QUERY|STATEMENT|LINE \d+):.*\z/m
  # ActiveRecord::RecordNotFound quotes the conditions of the query
  RECORD_CONDITIONS = /\[WHERE .*\]/m

  def self.utf8(text)
    return text.scrub if text.encoding == Encoding::UTF_8
    return text.dup.force_encoding(Encoding::UTF_8).scrub if text.encoding == Encoding::BINARY

    text.encode(Encoding::UTF_8, invalid: :replace, undef: :replace)
  end

  def initialize(sql_filter:, terms: [])
    @sql_filter = sql_filter
    @terms = terms_pattern(terms)
  end

  def call(text)
    text = self.class.utf8(text)
    text = text.gsub(@terms) { |match| Regexp.last_match[:constant] ? match : MASK } if @terms
    text = text.sub(RECORD_CONDITIONS) { |conditions| @sql_filter.call(conditions, limit: nil) }
    text = filter_postgres_error(text) if POSTGRES_ERROR.match?(text)
    text = text.sub(LEADING_URL_WITH_QUERY, '\1').gsub(URL_WITH_QUERY, '\1')
    [SSN, *DATES].reduce(text) { |result, pattern| result.gsub(pattern, MASK) }
  end

  private

  def filter_postgres_error(text)
    text.
      sub(POSTGRES_SECTIONS, '').
      rstrip.
      sub(/: ".*\z/m, %(: "#{MASK}")).
      gsub(/\b(near|value) ".*"/m, %(\\1 "#{MASK}"))
  end

  def terms_pattern(terms)
    usable = terms.
      map { |term| self.class.utf8(term).strip }.
      select { |term| term.size.between?(MIN_TERM_LENGTH, MAX_TERM_LENGTH) && term != MASK }.
      uniq.
      first(MAX_TERMS)
    return if usable.empty?

    # Longest first, so a term is not left partly in place by a shorter one it starts with
    alternatives = Regexp.union(usable.sort_by { |term| -term.size }).source
    /(?<![[:alnum:]])(?:(?<constant>#{NAMESPACED_CONSTANT})|(?:#{alternatives})(?![[:alnum:]]))/i
  end
end
