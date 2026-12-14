###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

module HmisCsvTwentyTwenty::Importer::ImportConcern
  extend ActiveSupport::Concern

  included do
    belongs_to :importer_log, optional: true

    # If the model is paranoid, include the deleted rows by default
    default_scope do
      if paranoid?
        with_deleted
      else
        all
      end
    end

    def hmis_data
      slice(*self.class.hmis_structure(version: '2020').keys)
    end
  end
end
