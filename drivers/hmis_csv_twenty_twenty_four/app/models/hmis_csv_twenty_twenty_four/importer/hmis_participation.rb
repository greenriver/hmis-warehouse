###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

module HmisCsvTwentyTwentyFour::Importer
  class HmisParticipation < GrdaWarehouse::Hud::Base
    include ::HmisStructure::HmisParticipation
    include ImportConcern

    # Because GrdaWarehouse::Hud::* defines the table name, we can't use table_name_prefix :(
    self.table_name = 'hmis_2024_hmis_participations'

    has_one :destination_record, **hud_assoc(:HMISParticipationID, 'HmisParticipation')
  end
end
