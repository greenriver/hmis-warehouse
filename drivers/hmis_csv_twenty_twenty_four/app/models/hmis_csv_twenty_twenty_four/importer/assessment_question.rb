###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

module HmisCsvTwentyTwentyFour::Importer
  class AssessmentQuestion < GrdaWarehouse::Hud::Base
    include ::HmisStructure::AssessmentQuestion
    include ImportConcern

    # Because GrdaWarehouse::Hud::* defines the table name, we can't use table_name_prefix :(
    self.table_name = 'hmis_2024_assessment_questions'
    self.primary_key = 'id'

    has_one :destination_record, **hud_assoc(:AssessmentQuestionID, 'AssessmentQuestion')
  end
end
