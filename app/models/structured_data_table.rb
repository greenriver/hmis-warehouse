###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

# Flattens a hash, an array of hashes, or an array of arrays of hashes into table rows and renders
# them as HTML. Values of any other shape render as pretty-printed JSON.
class StructuredDataTable
  GROUP_KEY = 'group'

  attr_reader :value, :boolean_formatter

  def initialize(value, columns: {}, boolean_formatter: ->(v) { v ? 'Yes' : 'No' })
    @value = value
    @column_labels = columns.to_h.transform_keys(&:to_s)
    @boolean_formatter = boolean_formatter
  end

  # @return [Array<Hash{String=>Object}>, nil] nil when the value cannot be flattened
  def rows
    return @rows if defined?(@rows)

    @rows = flatten_value
  end

  def tabular?
    !rows.nil?
  end

  # @return [Hash{String=>String}] ordered key => label
  def columns
    return {} unless tabular?

    keys = rows.flat_map(&:keys).uniq
    result = {}
    result[GROUP_KEY] = @column_labels.fetch(GROUP_KEY, 'Group') if keys.include?(GROUP_KEY)
    @column_labels.each { |key, label| result[key] = label if keys.include?(key) }
    keys.each { |key| result[key] ||= key.humanize }
    result
  end

  def to_html
    return pre_html unless tabular?
    return ''.html_safe if rows.empty? || columns.empty?

    # The scroll container keeps a table wider than its cell from spilling over neighboring cells.
    html.content_tag(:div, class: 'overflow-auto') do
      html.content_tag(:table, class: 'table table-sm table-bordered mb-0') do
        html.content_tag(:tbody) do
          html.safe_join(value.is_a?(Hash) ? field_rows : [header_row] + body_rows)
        end
      end
    end
  end

  private

  def html
    ActionController::Base.helpers
  end

  # The header sits in tbody because the report tables make every thead th sticky.
  def header_row
    html.content_tag(:tr) { html.safe_join(columns.values.map { |label| html.content_tag(:th, label, class: 'text-nowrap') }) }
  end

  # A single hash reads down the page as label/value pairs, so a wide hash fits a narrow cell.
  def field_rows
    row = rows.first
    columns.map do |key, label|
      html.content_tag(:tr) do
        html.content_tag(:th, label, class: 'c-table__field-label', scope: 'row') +
          html.content_tag(:td, cell_value(row[key]), class: 'text-nowrap')
      end
    end
  end

  # Rows of a group are adjacent, so the group number is written once, spanning them.
  def body_rows
    rows.chunk_while { |a, b| a[GROUP_KEY] == b[GROUP_KEY] }.flat_map do |group_rows|
      group_rows.each_with_index.map { |row, index| body_row(row, group_size: index.zero? ? group_rows.size : nil) }
    end
  end

  # group_size is nil for rows whose group cell is spanned from an earlier row.
  def body_row(row, group_size:)
    html.content_tag(:tr) do
      html.safe_join(
        columns.keys.filter_map do |key|
          next html.content_tag(:td, cell_value(row[key])) unless key == GROUP_KEY
          next unless group_size

          html.content_tag(:td, cell_value(row[key]), rowspan: group_size, class: 'align-middle')
        end,
      )
    end
  end

  def cell_value(cell)
    case cell
    when nil then ''
    when true, false then boolean_formatter.call(cell)
    else String.new(cell.to_s)
    end
  end

  def pre_html
    html.content_tag(:pre, JSON.pretty_generate(value))
  end

  def flatten_value
    case value
    when Hash
      scalar_row(value)&.then { |row| [row] }
    when Array
      return [] if value.empty?
      return flatten_hashes(value) if value.all?(Hash)
      return flatten_groups(value) if value.all?(Array)

      nil
    end
  end

  def flatten_hashes(hashes)
    result = hashes.map { |hash| scalar_row(hash) }
    result.include?(nil) ? nil : result
  end

  def flatten_groups(groups)
    return nil unless groups.all? { |group| group.all?(Hash) }

    result = groups.each_with_index.flat_map do |group, index|
      group.map { |hash| scalar_row(hash)&.then { |row| { GROUP_KEY => index + 1 }.merge(row) } }
    end
    result.include?(nil) ? nil : result
  end

  def scalar_row(hash)
    return nil if hash.values.any? { |v| v.is_a?(Array) || v.is_a?(Hash) }

    hash.transform_keys(&:to_s)
  end
end
