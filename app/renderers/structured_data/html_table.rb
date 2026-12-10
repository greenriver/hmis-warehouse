###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

module StructuredData
  # Renders a Table as HTML. A record (single hash) reads down the page as label/value rows; other
  # tabular values render as a header row over body rows; anything else renders as pretty JSON.
  class HtmlTable
    attr_reader :table

    def self.render(value, spec: ColumnSpec::NONE)
      new(Table.new(value, spec: spec)).to_html
    end

    def initialize(table)
      @table = table
    end

    def to_html
      return pre_html unless table.tabular?
      return ''.html_safe if table.rows.empty? || columns.empty?

      # The scroll container keeps a table wider than its cell from spilling over neighboring cells.
      html.content_tag(:div, class: 'overflow-auto') do
        html.content_tag(:table, class: 'table table-sm table-bordered mb-0') do
          html.content_tag(:tbody) do
            html.safe_join(table.record? ? field_rows : [header_row] + body_rows)
          end
        end
      end
    end

    private

    def html
      @html ||= ActionController::Base.helpers
    end

    def model_helper
      @model_helper ||= Reports::ModelApplicationHelper.new
    end

    def columns
      @columns ||= table.columns
    end

    # The header sits in tbody because the report tables make every thead th sticky.
    def header_row
      html.content_tag(:tr) { html.safe_join(columns.values.map { |label| html.content_tag(:th, label, class: 'text-nowrap') }) }
    end

    # A single hash reads down the page as label/value pairs, so a wide hash fits a narrow cell.
    def field_rows
      row = table.rows.first
      columns.map do |key, label|
        html.content_tag(:tr) do
          html.content_tag(:th, label, class: 'c-table__field-label', scope: 'row') +
            html.content_tag(:td, cell_value(row[key]), class: 'text-nowrap')
        end
      end
    end

    # Rows of a group are adjacent, so the group number is written once, spanning them.
    def body_rows
      group_key = Table::GROUP_KEY
      table.rows.chunk_while { |a, b| a[group_key] == b[group_key] }.flat_map do |group_rows|
        group_rows.each_with_index.map { |row, index| body_row(row, group_size: index.zero? ? group_rows.size : nil) }
      end
    end

    # group_size is nil for rows whose group cell is spanned from an earlier row.
    def body_row(row, group_size:)
      html.content_tag(:tr) do
        html.safe_join(
          columns.keys.filter_map do |key|
            next html.content_tag(:td, cell_value(row[key])) unless key == Table::GROUP_KEY
            next unless group_size

            html.content_tag(:td, cell_value(row[key]), rowspan: group_size, class: 'align-middle')
          end,
        )
      end
    end

    def cell_value(cell)
      case cell
      when nil then ''
      when true, false then model_helper.yes_no(cell)
      else String.new(cell.to_s)
      end
    end

    def pre_html
      html.content_tag(:pre, JSON.pretty_generate(table.value))
    end
  end
end
