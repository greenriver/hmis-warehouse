###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

class HmisCsvValidation::NonBlank < HmisCsvValidation::Error
  def self.title
    'Missing required value'
  end
end
