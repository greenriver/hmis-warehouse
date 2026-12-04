###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'
require 'csv'
require 'tmpdir'

# Test design: Tier 2 — data retention. Rows that depend on an enrollment the
# import removes must be soft-deleted, not left live and orphaned. Counts with
# deleted rows included prove the rows existed; the untouched enrollment guards
# against over-deletion.
RSpec.describe 'HUD CSV soft-deletion of rows that depend on a removed enrollment', type: :model do
  fixtures_root = 'drivers/hmis_csv_importer/spec/fixtures/files/twenty_twenty_six'
  base_fixture = File.join(fixtures_root, 'enrollment_test_files', 'source')
  template_fixture = File.join(fixtures_root, 'validation_files', 'source')

  removed_enrollment_id = '557331'
  kept_enrollment_id = '557890'
  personal_ids = {
    removed_enrollment_id => '2f4b963171644a8b9902bdfe79a4b403',
    kept_enrollment_id => '4c9da990d51b4ed1a2e45b972aeaecee',
  }
  dependent_classes = {
    'Disabilities.csv' => GrdaWarehouse::Hud::Disability,
    'IncomeBenefits.csv' => GrdaWarehouse::Hud::IncomeBenefit,
    'Services.csv' => GrdaWarehouse::Hud::Service,
  }

  def read_table(path)
    CSV.read(path, headers: true)
  end

  def write_table(path, headers, rows)
    CSV.open(path, 'w') do |csv|
      csv << headers
      rows.each { |row| csv << row.fields }
    end
  end

  # Disabilities and IncomeBenefits rows cloned from a valid template row, one per enrollment
  def build_dependent_rows(template_dir, file_name, id_column, export_id, enrollment_ids, personal_ids)
    table = read_table(File.join(template_dir, file_name))
    template = table.first
    enrollment_ids.map do |enrollment_id|
      row = template.dup
      row[id_column] = "#{file_name}-#{enrollment_id}"
      row['EnrollmentID'] = enrollment_id
      row['PersonalID'] = personal_ids.fetch(enrollment_id)
      row['ExportID'] = export_id
      row
    end.then { |rows| [table.headers, rows] }
  end

  def import_dir(dir)
    import_hmis_csv_fixture(dir, version: 'AutoMigrate', run_jobs: false, stop_version: '2026')
  end

  def live_and_total_counts(klass, enrollment_id)
    scope = klass.with_deleted.where(data_source_id: @data_source.id, EnrollmentID: enrollment_id)
    [scope.where(DateDeleted: nil).count, scope.count]
  end

  before(:all) do
    HmisCsvImporter::Utility.clear!
    GrdaWarehouse::Utility.clear!

    @tmp_root = Dir.mktmpdir('pending_delete_dependents')
    initial_dir = File.join(@tmp_root, 'initial')
    update_dir = File.join(@tmp_root, 'update')
    initial_source = File.join(initial_dir, 'source')
    update_source = File.join(update_dir, 'source')
    FileUtils.mkdir_p(initial_dir)
    FileUtils.cp_r(base_fixture, initial_source)
    export_id = read_table(File.join(base_fixture, 'Export.csv')).first['ExportID']

    enrollment_ids = [removed_enrollment_id, kept_enrollment_id]
    { 'Disabilities.csv' => 'DisabilitiesID', 'IncomeBenefits.csv' => 'IncomeBenefitsID' }.each do |file_name, id_column|
      headers, rows = build_dependent_rows(template_fixture, file_name, id_column, export_id, enrollment_ids, personal_ids)
      write_table(File.join(initial_source, file_name), headers, rows)
    end

    @loader = import_dir(initial_dir)
    @before_counts = dependent_classes.transform_values do |klass|
      [removed_enrollment_id, kept_enrollment_id].index_with { |id| live_and_total_counts(klass, id) }
    end

    FileUtils.mkdir_p(update_dir)
    FileUtils.cp_r(initial_source, update_source)
    ['Enrollment.csv', 'Exit.csv', *dependent_classes.keys].each do |file_name|
      path = File.join(update_source, file_name)
      table = read_table(path)
      write_table(path, table.headers, table.reject { |row| row['EnrollmentID'] == removed_enrollment_id })
    end
    import_dir(update_dir)
  end

  after(:all) do
    FileUtils.rm_rf(@tmp_root) if @tmp_root
    HmisCsvImporter::Utility.clear!
    GrdaWarehouse::Utility.clear!
  end

  it 'imports rows for the enrollment in every dependent file before the removal' do
    dependent_classes.each_key do |file_name|
      live, total = @before_counts[file_name][removed_enrollment_id]
      expect([file_name, live]).to eq([file_name, total])
      expect([file_name, total]).not_to eq([file_name, 0])
    end
  end

  it 'soft-deletes the removed enrollment\'s disabilities, income records and services' do
    dependent_classes.each do |file_name, klass|
      _, total_before = @before_counts[file_name][removed_enrollment_id]
      live, total = live_and_total_counts(klass, removed_enrollment_id)
      expect([file_name, live, total]).to eq([file_name, 0, total_before])
    end
  end

  it 'leaves another enrollment\'s related rows live' do
    dependent_classes.each do |file_name, klass|
      expect([file_name, live_and_total_counts(klass, kept_enrollment_id)]).
        to eq([file_name, @before_counts[file_name][kept_enrollment_id]])
    end
  end
end
