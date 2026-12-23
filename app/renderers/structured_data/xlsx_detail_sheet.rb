###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

module StructuredData
  # Writes one worksheet of structured-column rows, one row per entry, headed by the reference
  # column of the main sheet so each row can be matched back to its source row.
  class XlsxDetailSheet
    ISO_DATE = /\A\d{4}-\d{2}-\d{2}\z/

    def initialize(workbook:, name:, reference_title:, spec:)
      @workbook = workbook
      @name = name
      @reference_title = reference_title
      @spec = spec
    end

    # @param entries [Array<{ reference: Object, row: Hash{String=>Object} }>]
    # @return [Axlsx::Worksheet, nil] nil when there are no entries
    def add(entries)
      return nil if entries.empty?

      columns = Table.new(entries.map { |entry| entry[:row] }, spec: @spec).columns
      title = @workbook.styles.add_style(sz: 12, b: true, alignment: { horizontal: :center })
      date_style = @workbook.styles.add_style(format_code: 'yyyy-mm-dd')

      @workbook.add_worksheet(name: @name) do |sheet|
        sheet.add_row([@reference_title] + columns.values, style: title)
        entries.each do |entry|
          values = [entry[:reference]]
          types = [nil]
          styles = [nil]
          columns.each_key do |column|
            value, type, style = cell(column, entry[:row][column], date_style)
            values << value
            types << type
            styles << style
          end
          sheet.add_row(values, types: types, style: styles)
        end
      end
    end

    private

    # @return [Array] value, caxlsx type (nil to infer), style
    def cell(column, value, date_style)
      if @spec.date?(column) && (date = parse_date(value))
        [date, :date, date_style]
      elsif @spec.text?(column)
        [value&.to_s, :string, nil]
      else
        [value, nil, nil]
      end
    end

    def parse_date(value)
      return value if value.is_a?(Date)
      return nil unless value.is_a?(String) && value.match?(ISO_DATE)

      Date.iso8601(value)
    rescue Date::Error
      nil
    end
  end
end
