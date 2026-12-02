###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

module HmisCsvImporter::GrdaWarehouse::Hud
  module ProjectExtension
    extend ActiveSupport::Concern

    included do
      has_many :imported_items_2022, class_name: '::HmisCsvTwentyTwentyTwo::Importer::Project', primary_key: [:ProjectID, :data_source_id], foreign_key: [:ProjectID, :data_source_id]
      has_many :loaded_items_2022, class_name: '::HmisCsvTwentyTwentyTwo::Loader::Project', primary_key: [:ProjectID, :data_source_id], foreign_key: [:ProjectID, :data_source_id]

      def can_set_combine_enrollments?(user)
        user.can_manage_config? &&
          !data_source.hmis? &&
          GrdaWarehouse::DataSource.editable_by(user).where(id: data_source_id).exists?
      end

      def combine_enrollments_extension_enabled?
        HmisCsvImporter::Aggregated::CombineEnrollments.checked?(data_source)
      end

      def aggregated_enrollments_seeded?
        HmisCsvImporter::Aggregated::Enrollment.where(data_source_id: data_source_id, ProjectID: self.ProjectID).exists?
      end

      def seed_aggregated_enrollments!
        return if aggregated_enrollments_seeded?

        HmisCsvImporter::Aggregated::Enrollment.transaction do
          copy_data_to_aggregates(enrollments, HmisCsvImporter::Aggregated::Enrollment)
          copy_data_to_aggregates(exits, HmisCsvImporter::Aggregated::Exit)
        end
      end

      def enable_enrollment_aggregation!
        enable = HmisCsvImporter::Aggregated::CombineEnrollments.enable[:import_aggregators].deep_stringify_keys
        existing = (data_source.import_aggregators || {}).deep_stringify_keys
        merged = existing.merge(enable) { |_key, current, added| Array(current) | Array(added) }

        transaction do
          data_source.update!(import_aggregators: merged)
          update!(combine_enrollments: true)
        end
      end

      def convert_to_aggregated!
        enable_enrollment_aggregation!
        seed_aggregated_enrollments!
      end

      private def copy_data_to_aggregates(scope, destination_class)
        pseudo_importer_log = HmisCsvImporter::Importer::ImporterLog.new(id: 0)
        scope.find_in_batches do |batch|
          look_asides = []
          batch.each do |row|
            data = row.slice(row.class.hmis_structure(version: HudHelper.current_version).keys)
            data.merge!(
              source_type: row.class.name,
              source_id: row.id,
              data_source_id: data_source_id,
              importer_log_id: pseudo_importer_log.id,
              pre_processed_at: Time.current,
            )
            new_item = destination_class.new(data)
            new_item.set_source_hash
            look_asides << new_item
          end
          destination_class.import(look_asides)
        end
      end
    end
  end
end
