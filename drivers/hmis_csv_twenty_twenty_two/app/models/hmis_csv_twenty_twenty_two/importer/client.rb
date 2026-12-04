###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

module HmisCsvTwentyTwentyTwo::Importer
  class Client < GrdaWarehouse::Hud::Base
    @skip_hispanic_alias = true
    include ::HmisStructure::Client
    include ImportConcern

    # Because GrdaWarehouse::Hud::* defines the table name, we can't use table_name_prefix :(
    self.table_name = 'hmis_2022_clients'
    self.primary_key = 'id'

    has_one :destination_record, **hud_assoc(:PersonalID, 'Client')
  end
end
