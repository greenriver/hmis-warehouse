###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

module HmisCsvTwentyTwenty::Importer
  class CurrentLivingSituation < GrdaWarehouse::Hud::Base
    include ::HmisStructure::CurrentLivingSituation
    include ImportConcern

    # Because GrdaWarehouse::Hud::* defines the table name, we can't use table_name_prefix :(
    self.table_name = 'hmis_2020_current_living_situations'

    has_one :destination_record, **hud_assoc(:CurrentLivingSitID, 'CurrentLivingSituation')
  end
end
