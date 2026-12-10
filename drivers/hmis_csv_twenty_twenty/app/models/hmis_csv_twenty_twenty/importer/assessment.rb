###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

module HmisCsvTwentyTwenty::Importer
  class Assessment < GrdaWarehouse::Hud::Base
    include ::HmisStructure::Assessment
    include ImportConcern

    # Because GrdaWarehouse::Hud::* defines the table name, we can't use table_name_prefix :(
    self.table_name = 'hmis_2020_assessments'

    has_one :destination_record, **hud_assoc(:AssessmentID, 'Assessment')
  end
end
