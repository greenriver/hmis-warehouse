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

  it 'drops an unmapped name, removes a file key left empty, and logs the data source id' do
    ds = create_source(
      cleanups: {
        'Enrollment' => ['HmisCsvTwentyTwenty::HmisCsvCleanup::MoveInOutsideEnrollment', 'HmisCsvTwentyTwenty::HmisCsvCleanup::NoSuchCleanup'],
        'Client' => ['HmisCsvTwentyTwenty::HmisCsvCleanup::AnotherMissing'],
      },
    )
    allow(Rails.logger).to receive(:warn)

    run_up

    expect(ds.reload.import_cleanups).to eq('Enrollment' => ['HmisCsvImporter::HmisCsvCleanup::MoveInOutsideEnrollment'])
    expect(Rails.logger).to have_received(:warn).with(/NoSuchCleanup.*data source #{ds.id}/)
    expect(Rails.logger).to have_received(:warn).with(/AnotherMissing.*data source #{ds.id}/)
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
