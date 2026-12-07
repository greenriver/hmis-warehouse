###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

class HmisCsvValidation::Length < HmisCsvValidation::Error
  def self.title
    'Incorrect column length'
  end
end
