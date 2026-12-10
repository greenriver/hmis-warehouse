###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

module HmisCsvTwentyTwenty::Loader
  class Enrollment < GrdaWarehouse::Hud::Base
    include LoaderConcern
    include ::HmisStructure::Enrollment
    include ::HmisStructure::EnrollmentAddressPii

    # Because GrdaWarehouse::Hud::* defines the table name, we can't use table_name_prefix :(
    self.table_name = 'hmis_csv_2020_enrollments'
  end
end
