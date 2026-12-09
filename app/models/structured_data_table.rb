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

    html.content_tag(:table, class: 'table table-sm table-bordered mb-0') do
      html.content_tag(:tbody) do
        html.safe_join([header_row] + rows.map { |row| body_row(row) })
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

  def body_row(row)
    html.content_tag(:tr) do
      html.safe_join(columns.keys.map { |key| html.content_tag(:td, cell_value(row[key])) })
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
