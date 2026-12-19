###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

module StructuredData
  # How a structured column displays: labels (also set column order), identifiers written as Excel
  # text so leading zeros survive, and ISO dates written as Excel dates.
  ColumnSpec = Data.define(:labels, :text_columns, :date_columns) do
    def initialize(labels: {}, text_columns: [], date_columns: [])
      super(
        labels: labels.to_h.transform_keys(&:to_s).freeze,
        text_columns: text_columns.map(&:to_s).freeze,
        date_columns: date_columns.map(&:to_s).freeze,
      )
    end

    def text?(key)
      text_columns.include?(key.to_s)
    end

    def date?(key)
      date_columns.include?(key.to_s)
    end

    def described?
      labels.any? || text_columns.any? || date_columns.any?
    end
  end

  ColumnSpec::NONE = ColumnSpec.new
end
