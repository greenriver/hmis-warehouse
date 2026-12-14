###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

class HmisCsvValidation::ValidFormat < HmisCsvValidation::Validation
  def self.title
    'Expected pattern was not found'
  end
end
