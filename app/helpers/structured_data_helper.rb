###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

# View wrapper around StructuredData::HtmlTable. Cell values are never marked html_safe.
module StructuredDataHelper
  # Returns nil for scalars so the caller can format them.
  def structured_data_cell(value, spec: StructuredData::ColumnSpec::NONE)
    return unless value.is_a?(Array) || value.is_a?(Hash)

    StructuredData::HtmlTable.render(value, spec: spec)
  end

  def structured_data_rows(value)
    StructuredDataTable.new(value).rows
  end

  def structured_data_columns(rows, columns: {})
    StructuredDataTable.new(rows || [], columns: columns).columns
  end

  def structured_data_table(value, columns: {})
    StructuredDataTable.new(value, columns: columns, boolean_formatter: ->(v) { yes_no(v) }).to_html
  end
end
