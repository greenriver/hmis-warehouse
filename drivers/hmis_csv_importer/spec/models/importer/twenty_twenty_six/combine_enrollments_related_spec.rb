###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'

module CombineEnrollmentsRelatedHelpers
  FIXTURE = 'drivers/hmis_csv_importer/spec/fixtures/files/twenty_twenty_six/combine_enrollments_related'

  def import_fixture(data_source)
    import_fixture_from(FIXTURE, data_source)
  end

  def import_fixture_from(path, data_source)
    import_hmis_csv_fixture(
      path,
      data_source: data_source,
      version: 'AutoMigrate',
      run_jobs: false,
      stop_version: '2026',
    )
  end

  def live_income_benefit_ids(enrollment_id)
    GrdaWarehouse::Hud::IncomeBenefit.where(EnrollmentID: enrollment_id).pluck(:IncomeBenefitsID)
  end

  def live_service_ids(enrollment_id)
    GrdaWarehouse::Hud::Service.where(EnrollmentID: enrollment_id).pluck(:ServicesID)
  end
end

RSpec.describe 'Combine Enrollments related records', type: :model do
  include CombineEnrollmentsRelatedHelpers

  before(:all) do
    GrdaWarehouse::Utility.clear!
    HmisCsvImporter::Utility.clear!
    data_source = create(:unversioned_combined_enrollments_ds)
    create(:unversioned_combined_enrollment_project, data_source_id: data_source.id, ProjectID: 'P-1')
    import_fixture(data_source)
  end

  after(:all) do
    GrdaWarehouse::Utility.clear!
    HmisCsvImporter::Utility.clear!
  end

  it 'keeps one enrollment per contiguous stay' do
    expect(GrdaWarehouse::Hud::Enrollment.where(ProjectID: 'P-1').pluck(:EnrollmentID)).to contain_exactly('E-1', 'E-21', 'E-31', 'E-41', 'E-51', 'E-53')
  end

  it 'keeps the entry record and the final exit record on the surviving enrollment' do
    expect(live_income_benefit_ids('E-1')).to contain_exactly('IB-1-1', 'IB-3-3')
    expect(live_income_benefit_ids('E-21')).to contain_exactly('IB-21-1', 'IB-22-3')
  end

  it 'does not import records from merged-away enrollments' do
    dropped = ['IB-1-3', 'IB-2-1', 'IB-2-2', 'IB-2-3', 'IB-3-1', 'IB-X', 'IB-51-3', 'IB-52-1']
    expect(GrdaWarehouse::Hud::IncomeBenefit.with_deleted.where(IncomeBenefitsID: dropped)).to be_empty
    expect(live_income_benefit_ids(['E-2', 'E-3', 'E-22', 'E-52', 'E-54'])).to be_empty
  end

  it 'imports an open enrollment with its related records' do
    expect(GrdaWarehouse::Hud::Enrollment.find_by(EnrollmentID: 'E-31').exit).to be_nil
    expect(live_income_benefit_ids('E-31')).to contain_exactly('IB-31-1')
    expect(live_service_ids('E-31')).to contain_exactly('S-31')
  end

  it 'keeps the entry and exit records of a single-enrollment stay' do
    expect(live_income_benefit_ids('E-41')).to contain_exactly('IB-41-1', 'IB-41-3')
    expect(live_service_ids('E-41')).to contain_exactly('S-41')
  end

  it 'keeps each of a client\'s separate stays on that stay\'s surviving enrollment' do
    expect(live_income_benefit_ids('E-51')).to contain_exactly('IB-51-1', 'IB-52-3')
    expect(live_income_benefit_ids('E-53')).to contain_exactly('IB-53-1', 'IB-54-3')
    expect(live_service_ids('E-51')).to contain_exactly('S-51')
    expect(live_service_ids('E-53')).to contain_exactly('S-53')
  end

  it 'keeps each client\'s records on that client\'s enrollment' do
    expect(GrdaWarehouse::Hud::IncomeBenefit.where(EnrollmentID: 'E-1').pluck(:PersonalID).uniq).to eq(['C-1'])
    expect(GrdaWarehouse::Hud::Service.where(EnrollmentID: 'E-1').pluck(:PersonalID).uniq).to eq(['C-1'])
    expect(GrdaWarehouse::Hud::IncomeBenefit.where(EnrollmentID: 'E-21').pluck(:PersonalID).uniq).to eq(['C-2'])
    expect(GrdaWarehouse::Hud::Service.where(EnrollmentID: 'E-21').pluck(:PersonalID).uniq).to eq(['C-2'])
  end

  it 'keeps only the surviving enrollment\'s own bed nights' do
    expect(live_service_ids('E-1')).to contain_exactly('S-1')
    expect(live_service_ids('E-21')).to contain_exactly('S-21')
    expect(GrdaWarehouse::Hud::Service.with_deleted.where(ServicesID: ['S-2', 'S-3', 'S-22', 'S-52', 'S-54'])).to be_empty
  end

  it 'leaves records at a non-combined project alone' do
    expect(live_income_benefit_ids('E-9')).to contain_exactly('IB-9-1', 'IB-9-3')
    expect(live_service_ids('E-9')).to contain_exactly('S-9')
  end

  it 'records what it dropped and re-pointed' do
    summary = HmisCsvImporter::Importer::ImporterLog.order(:id).last.summary
    expect(summary['IncomeBenefits.csv']['enrollment_aggregation']).to eq('dropped' => 8, 'repointed' => 4)
  end
end

RSpec.describe 'Combine Enrollments related records imported twice', type: :model do
  include CombineEnrollmentsRelatedHelpers

  before(:all) do
    GrdaWarehouse::Utility.clear!
    HmisCsvImporter::Utility.clear!
    data_source = create(:unversioned_combined_enrollments_ds)
    create(:unversioned_combined_enrollment_project, data_source_id: data_source.id, ProjectID: 'P-1')
    import_fixture(data_source)
    import_fixture(data_source)
  end

  after(:all) do
    GrdaWarehouse::Utility.clear!
    HmisCsvImporter::Utility.clear!
  end

  it 'is stable when the same file is imported again' do
    expect(live_income_benefit_ids('E-1')).to contain_exactly('IB-1-1', 'IB-3-3')
    expect(live_income_benefit_ids('E-21')).to contain_exactly('IB-21-1', 'IB-22-3')
    expect(GrdaWarehouse::Hud::IncomeBenefit.with_deleted.where(IncomeBenefitsID: 'IB-3-3').pluck(:EnrollmentID)).to eq(['E-1'])
  end
end

RSpec.describe 'Combine Enrollments related records when aggregation is turned on later', type: :model do
  include CombineEnrollmentsRelatedHelpers

  before(:all) do
    GrdaWarehouse::Utility.clear!
    HmisCsvImporter::Utility.clear!
    data_source = create(:unversioned_combined_enrollments_ds, import_aggregators: {})
    project = create(
      :unversioned_combined_enrollment_project,
      data_source_id: data_source.id,
      ProjectID: 'P-1',
      combine_enrollments: false,
    )
    import_fixture(data_source)
    project.reload.enable_enrollment_aggregation!
    import_fixture(data_source)
  end

  after(:all) do
    GrdaWarehouse::Utility.clear!
    HmisCsvImporter::Utility.clear!
  end

  it 'soft-deletes enrollments and records left on merged-away enrollments' do
    expect(live_income_benefit_ids('E-1')).to contain_exactly('IB-1-1', 'IB-3-3')
    expect(GrdaWarehouse::Hud::IncomeBenefit.where(PersonalID: 'C-1', EnrollmentID: ['E-2', 'E-3'])).to be_empty
    expect(GrdaWarehouse::Hud::Service.where(EnrollmentID: ['E-2', 'E-3'])).to be_empty

    soft_deleted = lambda do |klass, key, ids|
      klass.with_deleted.where(key => ids).where.not(DateDeleted: nil).pluck(key)
    end
    expect(soft_deleted.call(GrdaWarehouse::Hud::Enrollment, :EnrollmentID, ['E-2', 'E-3'])).to contain_exactly('E-2', 'E-3')
    expect(soft_deleted.call(GrdaWarehouse::Hud::Service, :ServicesID, ['S-2', 'S-3'])).to contain_exactly('S-2', 'S-3')
    expect(soft_deleted.call(GrdaWarehouse::Hud::IncomeBenefit, :IncomeBenefitsID, ['IB-2-1', 'IB-3-1'])).to contain_exactly('IB-2-1', 'IB-3-1')
  end
end

RSpec.describe 'Combine Enrollments related records when an earlier night arrives in a later import', type: :model do
  include CombineEnrollmentsRelatedHelpers

  before(:all) do
    GrdaWarehouse::Utility.clear!
    HmisCsvImporter::Utility.clear!
    data_source = create(:unversioned_combined_enrollments_ds)
    create(:unversioned_combined_enrollment_project, data_source_id: data_source.id, ProjectID: 'P-1')

    # First file lacks E-1, so E-1 is stored after E-2 and E-3 despite the earliest EntryDate.
    Dir.mktmpdir do |dir|
      FileUtils.cp_r(File.join(CombineEnrollmentsRelatedHelpers::FIXTURE, 'source'), File.join(dir, 'source'))
      Dir.glob(File.join(dir, 'source', '*.csv')).each do |file|
        kept = File.readlines(file).reject { |line| line.match?(/\A(E-1,|X-E-1,|IB-1-|S-1,)/) }
        File.write(file, kept.join)
      end
      import_fixture_from(dir, data_source)
    end
    import_fixture(data_source)
  end

  after(:all) do
    GrdaWarehouse::Utility.clear!
    HmisCsvImporter::Utility.clear!
  end

  it 'makes the earliest enrollment the surviving enrollment' do
    expect(GrdaWarehouse::Hud::Enrollment.where(ProjectID: 'P-1', PersonalID: 'C-1').pluck(:EnrollmentID)).to eq(['E-1'])
  end

  it 'keeps the entry record and the final exit record on the earliest enrollment' do
    expect(live_income_benefit_ids('E-1')).to contain_exactly('IB-1-1', 'IB-3-3')
    expect(GrdaWarehouse::Hud::IncomeBenefit.where(PersonalID: 'C-1', EnrollmentID: ['E-2', 'E-3'])).to be_empty
  end
end

RSpec.describe 'Combine Enrollments exit-stage rows when a stay spans two imports', type: :model do
  include CombineEnrollmentsRelatedHelpers

  fixture_root = 'drivers/hmis_csv_importer/spec/fixtures/files/twenty_twenty_six'

  before(:all) do
    GrdaWarehouse::Utility.clear!
    HmisCsvImporter::Utility.clear!
    @data_source = create(:unversioned_combined_enrollments_ds)
    create(:unversioned_combined_enrollment_project, data_source_id: @data_source.id)
    import_fixture_from("#{fixture_root}/combine_enrollments_across_range_initial", @data_source)
    import_fixture_from("#{fixture_root}/combine_enrollments_across_range_update", @data_source)
  end

  after(:all) do
    GrdaWarehouse::Utility.clear!
    HmisCsvImporter::Utility.clear!
  end

  it 'keeps the later exit-stage row and soft-deletes the earlier one' do
    expect(live_income_benefit_ids('L-1')).to contain_exactly('IB-L1-1', 'IB-L2-3')
    superseded = GrdaWarehouse::Hud::IncomeBenefit.with_deleted.find_by(IncomeBenefitsID: 'IB-L1-3')
    expect(superseded.DateDeleted).not_to be_nil
  end

  it 'records the soft-deleted count in the import log summary' do
    summary = HmisCsvImporter::Importer::ImporterLog.where(data_source_id: @data_source.id).order(:id).last.summary

    expect(summary.dig('IncomeBenefits.csv', 'enrollment_aggregation', 'superseded')).to eq(1)
  end
end

module CombineEnrollmentsToggleHelpers
  # Imports a copy of the fixture with the given rows removed and the export range start moved.
  def import_filtered_fixture(data_source, drop:, range_start: nil, exit_changes: {})
    Dir.mktmpdir do |dir|
      FileUtils.cp_r(File.join(CombineEnrollmentsRelatedHelpers::FIXTURE, 'source'), File.join(dir, 'source'))
      Dir.glob(File.join(dir, 'source', '*.csv')).each do |file|
        lines = File.readlines(file).reject { |line| line.match?(drop) }
        lines = lines.map { |line| line.sub('2025-01-01,2025-01-31', "#{range_start},2025-01-31") } if range_start && File.basename(file) == 'Export.csv'
        if File.basename(file) == 'Exit.csv'
          lines = lines.map do |line|
            exit_id, new_exit_date = exit_changes.find { |id, _| line.start_with?("#{id},") }
            next line unless exit_id

            line.sub(/\A(#{exit_id},[^,]*,[^,]*,)\d{4}-\d{2}-\d{2}/, "\\1#{new_exit_date}").sub(',2024-12-01 00:00:00,user', ',2025-01-20 00:00:00,user')
          end
        end
        File.write(file, lines.join)
      end
      import_fixture_from(dir, data_source)
    end
  end
end

RSpec.describe 'Combine Enrollments related records when aggregation is turned off and on again', type: :model do
  include CombineEnrollmentsRelatedHelpers
  include CombineEnrollmentsToggleHelpers

  before(:all) do
    GrdaWarehouse::Utility.clear!
    HmisCsvImporter::Utility.clear!
    data_source = create(:unversioned_combined_enrollments_ds)
    project = create(:unversioned_combined_enrollment_project, data_source_id: data_source.id, ProjectID: 'P-1')
    import_fixture(data_source)

    project.update!(combine_enrollments: false)
    project.reload.enable_enrollment_aggregation!

    # The range starts on E-1's exit date, so raw E-1 is not open during it but E-2 and E-3 are resent.
    import_filtered_fixture(
      data_source,
      drop: /\A(E-1,|X-E-1,|IB-1-|S-1,)/,
      range_start: '2025-01-02',
      exit_changes: { 'X-E-3' => '2025-01-06' },
    )
  end

  after(:all) do
    GrdaWarehouse::Utility.clear!
    HmisCsvImporter::Utility.clear!
  end

  it 'keeps the earliest night on the surviving enrollment' do
    live = GrdaWarehouse::Hud::Enrollment.where(ProjectID: 'P-1', PersonalID: 'C-1')

    expect(live.pluck(:EnrollmentID, :EntryDate)).to eq([['E-1', Date.new(2025, 1, 1)]])
  end

  it 'moves the new final exit onto the surviving enrollment' do
    exits = GrdaWarehouse::Hud::Exit.where(PersonalID: 'C-1', EnrollmentID: ['E-1', 'E-2', 'E-3'])

    expect(exits.pluck(:ExitID, :EnrollmentID, :ExitDate)).to eq([['X-E-3', 'E-1', Date.new(2025, 1, 6)]])
  end

  it 'does not bring back merged-away enrollments' do
    expect(GrdaWarehouse::Hud::Enrollment.where(EnrollmentID: ['E-2', 'E-3'])).to be_empty
  end
end

RSpec.describe 'Combine Enrollments when an enrollment is deleted while aggregation is off', type: :model do
  include CombineEnrollmentsRelatedHelpers
  include CombineEnrollmentsToggleHelpers

  before(:all) do
    GrdaWarehouse::Utility.clear!
    HmisCsvImporter::Utility.clear!
    data_source = create(:unversioned_combined_enrollments_ds)
    project = create(:unversioned_combined_enrollment_project, data_source_id: data_source.id, ProjectID: 'P-1')
    import_fixture(data_source)

    project.update!(combine_enrollments: false)
    import_filtered_fixture(data_source, drop: /\A(E-52,|X-E-52,)/)
    @aggregate_ids_while_off = HmisCsvImporter::Aggregated::Enrollment.pluck(:ProjectID, :EnrollmentID)

    project.reload.enable_enrollment_aggregation!
    import_filtered_fixture(data_source, drop: /\A(E-52,|X-E-52,)/)
  end

  after(:all) do
    GrdaWarehouse::Utility.clear!
    HmisCsvImporter::Utility.clear!
  end

  it 'removes the deleted enrollment from the aggregate table while off' do
    aggregate_failures do
      expect(@aggregate_ids_while_off).not_to include(['P-1', 'E-52'])
      expect(@aggregate_ids_while_off).to include(['P-1', 'E-51'])
    end
  end

  it 'does not mirror projects that have no aggregate rows' do
    expect(@aggregate_ids_while_off.map(&:first).uniq).to eq(['P-1'])
  end

  it 'keeps E-51 closed on its own exit after re-enabling' do
    exit_dates = GrdaWarehouse::Hud::Exit.where(EnrollmentID: 'E-51').pluck(:ExitID, :ExitDate)

    aggregate_failures do
      expect(GrdaWarehouse::Hud::Enrollment.where(EnrollmentID: 'E-52')).to be_empty
      expect(exit_dates).to eq([['X-E-51', Date.new(2025, 1, 4)]])
    end
  end
end

RSpec.describe 'Combine Enrollments when an exit is edited while aggregation is off', type: :model do
  include CombineEnrollmentsRelatedHelpers
  include CombineEnrollmentsToggleHelpers

  before(:all) do
    GrdaWarehouse::Utility.clear!
    HmisCsvImporter::Utility.clear!
    data_source = create(:unversioned_combined_enrollments_ds)
    project = create(:unversioned_combined_enrollment_project, data_source_id: data_source.id, ProjectID: 'P-1')
    import_fixture(data_source)
    @aggregate_exit_before = HmisCsvImporter::Aggregated::Exit.where(ExitID: 'X-E-51').pluck(:ExitDate)

    project.update!(combine_enrollments: false)
    import_filtered_fixture(data_source, drop: /\Ano-row-matches/, exit_changes: { 'X-E-51' => '2025-01-03' })
    @aggregate_exit_while_off = HmisCsvImporter::Aggregated::Exit.where(ExitID: 'X-E-51').pluck(:ExitDate)
  end

  after(:all) do
    GrdaWarehouse::Utility.clear!
    HmisCsvImporter::Utility.clear!
  end

  it 'holds the original exit date in the aggregate table before the edit' do
    expect(@aggregate_exit_before).to eq([Date.new(2025, 1, 4)])
  end

  it 'updates the aggregate row with the edited exit date while off' do
    expect(@aggregate_exit_while_off).to eq([Date.new(2025, 1, 3)])
  end
end

RSpec.describe 'Combine Enrollments related records when a rolling window no longer covers the surviving enrollment', type: :model do
  include CombineEnrollmentsRelatedHelpers
  include CombineEnrollmentsToggleHelpers

  before(:all) do
    GrdaWarehouse::Utility.clear!
    HmisCsvImporter::Utility.clear!
    data_source = create(:unversioned_combined_enrollments_ds)
    create(:unversioned_combined_enrollment_project, data_source_id: data_source.id, ProjectID: 'P-1')
    import_fixture(data_source)

    # The window starts on E-1's exit date, so the file no longer has E-1 or its records, but still has E-2 and E-3.
    # Also gone: E-3's exit-stage row, E-21's entry-stage row, and all of E-9 at the non-combined project.
    import_filtered_fixture(
      data_source,
      drop: /\A(E-1,|X-E-1,|IB-1-|S-1,|IB-3-3,|IB-21-1,|E-9,|X-E-9,|IB-9-|S-9,)/,
      range_start: '2025-01-02',
    )
  end

  after(:all) do
    GrdaWarehouse::Utility.clear!
    HmisCsvImporter::Utility.clear!
  end

  def deleted_ids(klass, key, ids)
    klass.with_deleted.where(key => ids).where.not(DateDeleted: nil).pluck(key)
  end

  it 'keeps the surviving enrollment and its own records' do
    aggregate_failures do
      expect(GrdaWarehouse::Hud::Enrollment.where(ProjectID: 'P-1', PersonalID: 'C-1').pluck(:EnrollmentID)).to eq(['E-1'])
      expect(live_income_benefit_ids('E-1')).to contain_exactly('IB-1-1')
      expect(live_service_ids('E-1')).to contain_exactly('S-1')
    end
  end

  it 'deletes an exit-stage row the file dropped while the final enrollment is still in it' do
    expect(deleted_ids(GrdaWarehouse::Hud::IncomeBenefit, :IncomeBenefitsID, ['IB-3-3'])).to eq(['IB-3-3'])
  end

  it 'deletes a dropped record on a surviving enrollment the file still has' do
    expect(deleted_ids(GrdaWarehouse::Hud::IncomeBenefit, :IncomeBenefitsID, ['IB-21-1'])).to eq(['IB-21-1'])
  end

  it 'deletes a dropped enrollment and its records at a non-combined project' do
    aggregate_failures do
      expect(deleted_ids(GrdaWarehouse::Hud::Enrollment, :EnrollmentID, ['E-9'])).to eq(['E-9'])
      expect(deleted_ids(GrdaWarehouse::Hud::IncomeBenefit, :IncomeBenefitsID, ['IB-9-1', 'IB-9-3'])).to contain_exactly('IB-9-1', 'IB-9-3')
      expect(deleted_ids(GrdaWarehouse::Hud::Service, :ServicesID, ['S-9'])).to eq(['S-9'])
    end
  end

  it 'counts only the soft-deleted records as removed in the import log' do
    summary = HmisCsvImporter::Importer::ImporterLog.order(:id).last.summary
    deleted = GrdaWarehouse::Hud::IncomeBenefit.with_deleted.where.not(DateDeleted: nil).pluck(:IncomeBenefitsID)

    aggregate_failures do
      expect(deleted).to contain_exactly('IB-3-3', 'IB-21-1', 'IB-9-1', 'IB-9-3')
      expect(summary.dig('IncomeBenefits.csv', 'removed')).to eq(4)
    end
  end
end

RSpec.describe 'Combine Enrollments related records when a rolling window no longer covers any night of a stay', type: :model do
  include CombineEnrollmentsRelatedHelpers
  include CombineEnrollmentsToggleHelpers

  before(:all) do
    GrdaWarehouse::Utility.clear!
    HmisCsvImporter::Utility.clear!
    data_source = create(:unversioned_combined_enrollments_ds)
    create(:unversioned_combined_enrollment_project, data_source_id: data_source.id, ProjectID: 'P-1')
    import_fixture(data_source)

    # The window starts on the stay's exit date, so the file has none of E-1, E-2, E-3 or their records.
    import_filtered_fixture(
      data_source,
      drop: /\A(E-[123],|X-E-[123],|IB-[123]-|S-[123],)/,
      range_start: '2025-01-05',
    )
  end

  after(:all) do
    GrdaWarehouse::Utility.clear!
    HmisCsvImporter::Utility.clear!
  end

  it 'keeps the surviving enrollment with its entry record and the final exit-stage record' do
    aggregate_failures do
      expect(GrdaWarehouse::Hud::Enrollment.where(ProjectID: 'P-1', PersonalID: 'C-1').pluck(:EnrollmentID)).to eq(['E-1'])
      expect(live_income_benefit_ids('E-1')).to contain_exactly('IB-1-1', 'IB-3-3')
      expect(live_service_ids('E-1')).to contain_exactly('S-1')
    end
  end
end
