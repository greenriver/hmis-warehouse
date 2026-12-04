###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

FactoryBot.define do
  factory :importer_cleanup_move_ins_ds, class: 'GrdaWarehouse::DataSource' do
    name { 'Clean Up Move In Dates' }
    short_name { 'Move In' }
    source_type { :sftp }
    import_cleanups do
      {
        'Enrollment': ['HmisCsvImporter::HmisCsvCleanup::MoveInOutsideEnrollment'],
      }
    end
  end

  factory :importer_prepend_project_ids, class: 'GrdaWarehouse::DataSource' do
    name { 'Prepend Project Ids' }
    short_name { 'ProjectID' }
    source_type { :sftp }
    import_cleanups do
      {
        'Project': ['HmisCsvImporter::HmisCsvCleanup::PrependProjectId'],
      }
    end
  end

  factory :importer_append_project_ids, class: 'GrdaWarehouse::DataSource' do
    name { 'Append Project Ids' }
    short_name { 'ProjectID' }
    source_type { :sftp }
    import_cleanups do
      {
        'Project': ['HmisCsvImporter::HmisCsvCleanup::AppendProjectId'],
      }
    end
  end

  factory :importer_prepend_organization_ids, class: 'GrdaWarehouse::DataSource' do
    name { 'Prepend Organization Ids' }
    short_name { 'OrganizationID' }
    source_type { :sftp }
    import_cleanups do
      {
        'Organization': ['HmisCsvImporter::HmisCsvCleanup::PrependOrganizationId'],
      }
    end
  end

  factory :importer_append_organization_ids, class: 'GrdaWarehouse::DataSource' do
    name { 'Append Organization Ids' }
    short_name { 'OrganizationID' }
    source_type { :sftp }
    import_cleanups do
      {
        'Organization': ['HmisCsvImporter::HmisCsvCleanup::AppendOrganizationId'],
      }
    end
  end

  factory :importer_force_valid_enrollment_cocs, class: 'GrdaWarehouse::DataSource' do
    name { 'Force Valid CoCs' }
    short_name { 'CoCCode' }
    source_type { :sftp }
    import_cleanups do
      {
        'EnrollmentCoc': ['HmisCsvImporter::HmisCsvCleanup::ForceValidEnrollmentCoc'],
      }
    end
  end

  factory :importer_force_prioritized_placement_status, class: 'GrdaWarehouse::DataSource' do
    name { 'Set Prioritization Status' }
    short_name { 'Set Prioritization Status' }
    source_type { :s3 }
    import_cleanups do
      {
        'Assessment': ['HmisCsvImporter::HmisCsvCleanup::ForcePrioritizedPlacementStatus'],
      }
    end
  end

  factory :importer_delete_empty_enrollments_ds, class: 'GrdaWarehouse::DataSource' do
    name { 'Delete Empty Enrollments' }
    short_name { 'Empty Enrollments' }
    source_type { :sftp }
    import_cleanups do
      {
        'Enrollment': ['HmisCsvImporter::HmisCsvCleanup::DeleteEmptyEnrollments'],
      }
    end
  end

  factory :importer_ensure_relationships_ds, class: 'GrdaWarehouse::DataSource' do
    name { 'Ensure Relationships' }
    short_name { 'Ensure Relationships' }
    source_type { :s3 }
    import_cleanups do
      {
        'Enrollment': ['HmisCsvImporter::HmisCsvCleanup::EnforceRelationshipToHoh'],
      }
    end
  end

  factory :importer_keep_cls_outside_export_range_ds, class: 'GrdaWarehouse::DataSource' do
    name { 'Keep CLS Outside Export Range' }
    short_name { 'CLS Range' }
    source_type { :sftp }
    import_cleanups { HmisCsvImporter::HmisCsvCleanup::KeepCurrentLivingSituationsOutsideExportRange.enable[:import_cleanups] }
  end

  factory :importer_dont_cleanup_ds, class: 'GrdaWarehouse::DataSource' do
    name { 'Dont Clean Up Move In Dates' }
    short_name { 'Move In' }
    source_type { :sftp }
  end

  factory :importer_fix_incorrect_personal_ids_ds, class: 'GrdaWarehouse::DataSource' do
    name { 'Fix Incorrect Personal IDs' }
    short_name { 'Personal IDs' }
    source_type { :sftp }
    import_cleanups do
      {
        'Enrollment': ['HmisCsvImporter::PostIngestCleanup::FixIncorrectPersonalIdReferences'],
      }
    end
  end

  factory :fix_blank_household_ids, class: 'GrdaWarehouse::DataSource' do
    name { 'Fix blank household ids' }
    short_name { 'Household IDs' }
    source_type { :sftp }
    import_cleanups do
      {
        'HouseholdID': ['HmisCsvImporter::HmisCsvCleanup::FixBlankHouseholdIds'],
      }
    end
  end

  factory :fix_missing_total_monthly_income, class: 'GrdaWarehouse::DataSource' do
    name { 'Fix missing total monthly income' }
    short_name { 'Total Income' }
    source_type { :sftp }
    import_cleanups do
      {
        'IncomeBenefit': ['HmisCsvImporter::HmisCsvCleanup::FixMissingTotalMonthlyIncome'],
      }
    end
  end

  factory :fix_any_source_indicators, class: 'GrdaWarehouse::DataSource' do
    name { 'Fix any source indicators' }
    short_name { 'Any Source' }
    source_type { :sftp }
    import_cleanups { {} }
  end

  factory :make_sole_member_hoh, class: 'GrdaWarehouse::DataSource' do
    name { 'Make sole member HoH' }
    short_name { 'Sole HoH' }
    source_type { :sftp }
    import_cleanups do
      {
        'Enrollment': ['HmisCsvImporter::HmisCsvCleanup::MakeSoleMemberHoh'],
      }
    end
  end

  factory :remap_hud_keys_ds, class: 'GrdaWarehouse::DataSource' do
    name { 'Remap HUD Keys' }
    short_name { 'Remap Keys' }
    source_type { :sftp }
    source_id { 'TEST-SRC' }
    pre_process_hooks do
      { 'HmisCsvImporter::Loader::HudKeyRemapper' => true }
    end
  end

  factory :strip_unlinked_records_ds, class: 'GrdaWarehouse::DataSource' do
    name { 'Strip Unlinked Records' }
    short_name { 'Strip Unlinked' }
    source_type { :sftp }
    pre_process_hooks do
      { 'HmisCsvImporter::Loader::UnlinkedRecordFilter' => true }
    end
  end
end
