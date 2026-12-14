###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

module HmisCsvTwentyTwentyTwo::Loader
  class Export < GrdaWarehouse::Hud::Base
    include LoaderConcern
    include ::HmisStructure::Export
    # Because GrdaWarehouse::Hud::* defines the table name, we can't use table_name_prefix :(
    self.table_name = 'hmis_csv_2022_exports'

    attr_accessor :file_path

    # HmisCsvImporter::Loader reads Export.csv with the class for the upload's detected
    # version before auto-migration runs, so every migratable version needs this.
    def self.load_from_csv(file_path:, data_source_id:)
      new CSV.parse(
        File.read(File.join(file_path, hud_csv_file_name(version: '2022'))).gsub("\r\n", "\n"),
        headers: hud_csv_headers(version: '2022').map(&:to_s),
        liberal_parsing: true,
      ).drop(1).first.to_h.
        merge({ file_path: file_path, data_source_id: data_source_id })
    end

    scope :with_deleted, -> do
      current_scope
    end
  end
end
