###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

# Marks cell text that a spreadsheet would read as a formula, so it is shown as text
module SpreadsheetSafe
  FORMULA_PREFIXES = ['=', '+', '-', '@', "\t", "\n", "\r", '＝', '＋', '－', '＠'].freeze

  def self.text(value)
    return value unless value.is_a?(String)

    value.start_with?(*FORMULA_PREFIXES) ? "'#{value}" : value
  end
end
