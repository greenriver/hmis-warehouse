###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

module HmisCsvTwentyTwenty::Loader
  class EnrollmentCoc < GrdaWarehouse::Hud::Base
    include LoaderConcern
    include ::HmisStructure::EnrollmentCoc

    # Because GrdaWarehouse::Hud::* defines the table name, we can't use table_name_prefix :(
    self.table_name = 'hmis_csv_2020_enrollment_cocs'
  end
end
