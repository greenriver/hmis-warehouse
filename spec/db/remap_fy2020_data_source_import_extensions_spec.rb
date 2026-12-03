###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'
require Rails.root.join('db/warehouse/migrate/20261203120000_remap_fy2020_data_source_import_extensions.rb')

RSpec.describe RemapFy2020DataSourceImportExtensions do
  def run_up
    described_class.new.exec_migration(GrdaWarehouseBase.connection, :up)
  end

  def create_source(cleanups:, aggregators: {})
    GrdaWarehouse::DataSource.create!(
      name: "ds #{SecureRandom.hex(4)}",
      short_name: SecureRandom.hex(4),
      source_type: :sftp,
      import_cleanups: cleanups,
      import_aggregators: aggregators,
    )
  end

  it 'maps FY2020 cleanups and aggregators to their HmisCsvImporter equivalents' do
    ds = create_source(
      cleanups: {
        'Enrollment' => ['HmisCsvTwentyTwenty::HmisCsvCleanup::ForceValidEnrollmentCoc', 'HmisCsvTwentyTwenty::HmisCsvCleanup::DeleteEmptyEnrollments'],
        'Project' => ['HmisCsvTwentyTwenty::HmisCsvCleanup::PrependProjectId'],
      },
      aggregators: { 'Enrollment' => ['HmisCsvTwentyTwenty::Aggregated::CombineEnrollments'] },
    )

    run_up
    ds.reload

    expect(ds.import_cleanups).to eq(
      'Enrollment' => ['HmisCsvImporter::HmisCsvCleanup::ForceValidEnrollmentCoc', 'HmisCsvImporter::HmisCsvCleanup::DeleteEmptyEnrollments'],
      'Project' => ['HmisCsvImporter::HmisCsvCleanup::PrependProjectId'],
    )
    expect(ds.import_aggregators).to eq('Enrollment' => ['HmisCsvImporter::Aggregated::CombineEnrollments'])
  end

  it 'maps the remaining FY2020 cleanup names' do
    ds = create_source(
      cleanups: {
        'Organization' => ['HmisCsvTwentyTwenty::HmisCsvCleanup::PrependOrganizationId'],
        'Enrollment' => ['HmisCsvTwentyTwenty::HmisCsvCleanup::EnforceRelationshipToHoh'],
      },
    )

    run_up

    expect(ds.reload.import_cleanups).to eq(
      'Organization' => ['HmisCsvImporter::HmisCsvCleanup::PrependOrganizationId'],
      'Enrollment' => ['HmisCsvImporter::HmisCsvCleanup::EnforceRelationshipToHoh'],
    )
  end

  it 'lists a name once when the FY2020 name and its HmisCsvImporter equivalent share a key' do
    ds = create_source(
      cleanups: {
        'Project' => ['HmisCsvTwentyTwenty::HmisCsvCleanup::PrependProjectId', 'HmisCsvImporter::HmisCsvCleanup::PrependProjectId'],
      },
    )

    run_up

    expect(ds.reload.import_cleanups).to eq('Project' => ['HmisCsvImporter::HmisCsvCleanup::PrependProjectId'])
  end

  it 'moves ForceValidEnrollmentCoc from the EnrollmentCoc key to Enrollment, merging with existing names' do
    ds = create_source(
      cleanups: {
        'EnrollmentCoc' => ['HmisCsvTwentyTwenty::HmisCsvCleanup::ForceValidEnrollmentCoc'],
        'Enrollment' => ['HmisCsvTwentyTwenty::HmisCsvCleanup::DeleteEmptyEnrollments'],
      },
    )

    run_up
    cleanups = ds.reload.import_cleanups

    expect(cleanups.keys).to eq(['Enrollment'])
    expect(cleanups['Enrollment']).to match_array(
      [
        'HmisCsvImporter::HmisCsvCleanup::ForceValidEnrollmentCoc',
        'HmisCsvImporter::HmisCsvCleanup::DeleteEmptyEnrollments',
      ],
    )
  end

  it 'drops an unmapped name, removes a file key left empty, and logs the data source id' do
    ds = create_source(
      cleanups: {
        'Enrollment' => ['HmisCsvTwentyTwenty::HmisCsvCleanup::MoveInOutsideEnrollment', 'HmisCsvTwentyTwenty::HmisCsvCleanup::NoSuchCleanup'],
        'Client' => ['HmisCsvTwentyTwenty::HmisCsvCleanup::AnotherMissing'],
      },
    )
    allow(Rails.logger).to receive(:warn)
    migration = described_class.new
    allow(migration).to receive(:say)

    migration.exec_migration(GrdaWarehouseBase.connection, :up)

    expect(ds.reload.import_cleanups).to eq('Enrollment' => ['HmisCsvImporter::HmisCsvCleanup::MoveInOutsideEnrollment'])
    expect(Rails.logger).to have_received(:warn).with(/NoSuchCleanup.*data source #{ds.id}/)
    expect(Rails.logger).to have_received(:warn).with(/AnotherMissing.*data source #{ds.id}/)
    expect(migration).to have_received(:say).with(/NoSuchCleanup.*data source #{ds.id}/)
    expect(migration).to have_received(:say).with(/AnotherMissing.*data source #{ds.id}/)
  end

  it 'leaves data sources without FY2020 names unchanged' do
    current = { 'Project' => ['HmisCsvImporter::HmisCsvCleanup::PrependProjectId'] }
    ds = create_source(cleanups: current, aggregators: { 'Enrollment' => ['HmisCsvImporter::Aggregated::CombineEnrollments'] })
    empty = create_source(cleanups: {})

    expect { run_up }.not_to(change { [ds.reload.attributes, empty.reload.attributes] })
  end

  it 'is irreversible' do
    expect { described_class.new.exec_migration(GrdaWarehouseBase.connection, :down) }.to raise_error(ActiveRecord::IrreversibleMigration)
  end
end
