###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

# Replaces literal values in SQL with "?", for use in error reports. Numbers stay, except those
# with nine digits. A quoted string stays only where an ID column is compared (=, IN, LIKE) with something
# shaped like a record ID, because free text can also be compared with an ID column.
#
# The statement is read in one pass: separate passes for quotes, comments and identifiers would
# misread a quote that appears inside one of the others.
class SentrySqlFilter
  # All digits but not nine of them, 32 hex characters, or a UUID
  ID_VALUE = /\A(?:(?!\d{9}\z)\d+|\h{32}|\h{8}-\h{4}-\h{4}-\h{4}-\h{12})\z/
  ID_COLUMN = /\A"?(?:id|\w*_id|\w*ID)"?\z/
  DEFAULT_LIMIT = 4.kilobytes

  # An unterminated quote or comment runs to the end of the statement
  TOKEN = /
    (?<space>\s+)
    | (?<comment>--[^\n]*|\/\*.*?(?:\*\/|\z))
    | (?<literal>[eE]'(?:[^'\\]|\\.|'')*+(?:'|\\?\z)|\$(?<tag>(?:[[:alpha:]_]\w*)?)\$.*?(?:\$\k<tag>\$|\z))
    | (?<string>'(?:[^']|'')*+(?<closed>')?)
    | (?<name>"(?:[^"]|"")*+"|[[:alpha:]_][\w$]*)
    | (?<broken_name>"(?:[^"]|"")*+\z)
    | (?<number>\d[\w.]*)
    | (?<other>.)
  /mx

  # @param sensitive_key [#call] true for a column name whose values never stay
  def initialize(sensitive_key:)
    @sensitive_key = sensitive_key
  end

  # @param limit [Integer, nil] bytes of the statement to keep
  def call(sql, limit: DEFAULT_LIMIT)
    # Where the scan is in a comparison with an ID column: :column, :value, :in, :list, or nil
    state = nil
    statement = truncate(SentryTextFilter.utf8(sql), limit)
    filtered = statement.gsub(TOKEN) do |token|
      match = Regexp.last_match
      next token if match[:space]
      next '' if match[:comment]

      value = match[:string] || match[:number]
      if value
        keep = match[:number] ? !nine_digits?(token) : match[:closed] && state.in?([:value, :list]) && ID_VALUE.match?(token[1..-2])
        state = nil unless state == :list
        keep ? token : '?'
      elsif match[:literal] || match[:broken_name]
        state = nil
        '?'
      else
        state = next_state(state, token)
        token
      end
    end
    limit && sql.bytesize > limit ? "#{filtered}..." : filtered
  end

  private

  def next_state(state, token)
    return :value if state == :column && token.match?(/\A(?:=|I?LIKE)\z/i)
    return :in if state == :column && token.casecmp?('IN')
    return :list if (state == :in && token == '(') || (state == :list && token == ',')

    :column if ID_COLUMN.match?(token) && !@sensitive_key.call(token)
  end

  def nine_digits?(number)
    number[/\A[\d_]+/].delete('_').size == 9
  end

  # Drops the word at the cut, since part of a nine-digit number would no longer have nine digits
  def truncate(sql, limit)
    return sql if limit.nil? || sql.bytesize <= limit

    start = sql.byteslice(0, limit).scrub('')
    last_boundary = start.rindex(/[^\w']/)
    last_boundary ? start[0..last_boundary] : ''
  end
end
