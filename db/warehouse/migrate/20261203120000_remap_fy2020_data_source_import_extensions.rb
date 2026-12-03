###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

# The FY2020 importer extensions are gone; data sources that still enable them are pointed at the
# HmisCsvImporter equivalents. Any other entry that can't be resolved to a loadable class is dropped.
class RemapFy2020DataSourceImportExtensions < ActiveRecord::Migration[8.1]
  RENAMES = {
    'HmisCsvTwentyTwenty::HmisCsvCleanup::ForceValidEnrollmentCoc' => 'HmisCsvImporter::HmisCsvCleanup::ForceValidEnrollmentCoc',
    'HmisCsvTwentyTwenty::HmisCsvCleanup::MoveInOutsideEnrollment' => 'HmisCsvImporter::HmisCsvCleanup::MoveInOutsideEnrollment',
    'HmisCsvTwentyTwenty::HmisCsvCleanup::PrependProjectId' => 'HmisCsvImporter::HmisCsvCleanup::PrependProjectId',
    'HmisCsvTwentyTwenty::HmisCsvCleanup::PrependOrganizationId' => 'HmisCsvImporter::HmisCsvCleanup::PrependOrganizationId',
    'HmisCsvTwentyTwenty::HmisCsvCleanup::DeleteEmptyEnrollments' => 'HmisCsvImporter::HmisCsvCleanup::DeleteEmptyEnrollments',
    'HmisCsvTwentyTwenty::HmisCsvCleanup::EnforceRelationshipToHoh' => 'HmisCsvImporter::HmisCsvCleanup::EnforceRelationshipToHoh',
    'HmisCsvTwentyTwenty::Aggregated::CombineEnrollments' => 'HmisCsvImporter::Aggregated::CombineEnrollments',
  }.freeze
  # FY2020 stored this cleanup under 'EnrollmentCoc'; HmisCsvImporter reads it under 'Enrollment'.
  FILE_KEY_MOVES = {
    'HmisCsvImporter::HmisCsvCleanup::ForceValidEnrollmentCoc' => 'Enrollment',
  }.freeze
  COLUMNS = ['import_cleanups', 'import_aggregators'].freeze

  def up
    COLUMNS.each do |column|
      select_rows("SELECT id, #{column}::text FROM data_sources WHERE #{column}::text LIKE '%HmisCsvTwentyTwenty%'").each do |id, json|
        remapped = remap(JSON.parse(json), id, column)
        safety_assured do
          execute("UPDATE data_sources SET #{column} = #{quote(remapped.to_json)}::jsonb WHERE id = #{id.to_i}")
        end
      end
    end
  end

  def down
    raise ActiveRecord::IrreversibleMigration
  end

  private def remap(config, data_source_id, column)
    config.each_with_object({}) do |(file, names), result|
      Array(names).each do |name|
        new_name = name.start_with?('HmisCsvTwentyTwenty::') ? RENAMES[name] : name
        if new_name&.safe_constantize
          target = FILE_KEY_MOVES[new_name] || file
          result[target] = (result[target] || []) | [new_name]
        else
          message = "Dropping #{column} entry #{name} for #{file} on data source #{data_source_id}: no HmisCsvImporter equivalent"
          Rails.logger.warn(message)
          say(message)
        end
      end
    end
  end
end
