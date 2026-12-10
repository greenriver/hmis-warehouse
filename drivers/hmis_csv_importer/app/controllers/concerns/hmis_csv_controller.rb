###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

module HmisCsvController
  extend ActiveSupport::Concern

  included do
    private def importable_file_class(version:, filename:)
      HmisCsvImporter::Importer::Importer.importable_files(version)[filename]
    end

    private def importable_files_map(version:)
      HmisCsvImporter::Importer::Importer.importable_files_map(version)
    end

    private def viewable_import_for_importer_log!(importer_log)
      GrdaWarehouse::ImportLog.viewable_by(current_user).find_by!(importer_log_id: importer_log.id)
    end

    private def version(log, import)
      import.hmis_csv_version(log)
    end
  end
end
