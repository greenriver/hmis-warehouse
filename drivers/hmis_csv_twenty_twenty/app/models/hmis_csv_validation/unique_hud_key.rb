###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

class HmisCsvValidation::UniqueHudKey < HmisCsvValidation::Error
  def self.title
    'All primary keys must be unique'
  end
end
