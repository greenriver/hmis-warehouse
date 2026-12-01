###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

module HmisCsvImporter::HmisCsvCleanup
  class KeepCurrentLivingSituationsOutsideExportRange < Base
    def self.enable
      {
        import_cleanups: {
          'CurrentLivingSituation': ['HmisCsvImporter::HmisCsvCleanup::KeepCurrentLivingSituationsOutsideExportRange'],
        },
      }
    end

    def self.description
      'Only delete Current Living Situations dated within the export range, for vendors whose exports omit Current Living Situations dated outside it'
    end

    # The importer's scope already stops at ExportEndDate.
    def self.narrow_deletable_scope(scope, date_range:)
      scope.where(InformationDate: date_range.start..)
    end

    # This extension acts through narrow_deletable_scope; there is nothing to change in staging.
    def cleanup!
    end
  end
end
