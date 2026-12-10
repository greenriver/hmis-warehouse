###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

class HmisCsvValidation::OneHeadOfHousehold < HmisCsvValidation::Validation
  def self.title
    'Households must have exactly one head of household'
  end
end
