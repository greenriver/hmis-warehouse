###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

module HmisCsvTwentyTwenty::Importer
  class EmploymentEducation < GrdaWarehouse::Hud::Base
    include ::HmisStructure::EmploymentEducation
    include ImportConcern

    # Because GrdaWarehouse::Hud::* defines the table name, we can't use table_name_prefix :(
    self.table_name = 'hmis_2020_employment_educations'

    has_one :destination_record, **hud_assoc(:EmploymentEducationID, 'EmploymentEducation')
  end
end
