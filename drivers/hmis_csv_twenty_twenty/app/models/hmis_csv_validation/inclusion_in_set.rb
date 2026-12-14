###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

class HmisCsvValidation::InclusionInSet < HmisCsvValidation::Validation
  def self.title
    'Inclusion in specific set'
  end
end
