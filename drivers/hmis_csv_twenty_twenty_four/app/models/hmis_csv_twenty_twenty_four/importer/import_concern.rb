###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

module HmisCsvTwentyTwentyFour::Importer::ImportConcern
  extend ActiveSupport::Concern

  included do
    belongs_to :importer_log, optional: true, class_name: 'HmisCsvImporter::Importer::ImporterLog'

    # If the model is paranoid, include the deleted rows by default
    default_scope do
      if paranoid?
        with_deleted
      else
        all
      end
    end

    def self.hud_csv_version
      '2024'
    end

    def self.hmis_keys
      @hmis_keys ||= hmis_structure.keys
    end

    def hmis_data
      slice(*self.class.hmis_keys)
    end
  end
end
