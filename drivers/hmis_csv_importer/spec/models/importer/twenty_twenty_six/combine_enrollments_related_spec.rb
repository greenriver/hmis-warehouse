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
    expect(GrdaWarehouse::Hud::Enrollment.where(ProjectID: 'P-1').pluck(:EnrollmentID)).to contain_exactly('E-1', 'E-21')
  end

  it 'keeps the entry record and the final exit record on the surviving enrollment' do
    expect(live_income_benefit_ids('E-1')).to contain_exactly('IB-1-1', 'IB-3-3')
    expect(live_income_benefit_ids('E-21')).to contain_exactly('IB-21-1', 'IB-22-3')
  end

  it 'does not import records from merged-away enrollments' do
    dropped = ['IB-1-3', 'IB-2-1', 'IB-2-2', 'IB-2-3', 'IB-3-1', 'IB-X']
    expect(GrdaWarehouse::Hud::IncomeBenefit.with_deleted.where(IncomeBenefitsID: dropped)).to be_empty
    expect(live_income_benefit_ids(['E-2', 'E-3', 'E-22'])).to be_empty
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
    expect(GrdaWarehouse::Hud::Service.with_deleted.where(ServicesID: ['S-2', 'S-3', 'S-22'])).to be_empty
  end

  it 'leaves records at a non-combined project alone' do
    expect(live_income_benefit_ids('E-9')).to contain_exactly('IB-9-1', 'IB-9-3')
    expect(live_service_ids('E-9')).to contain_exactly('S-9')
  end

  it 'records what it dropped and re-pointed' do
    summary = HmisCsvImporter::Importer::ImporterLog.order(:id).last.summary
    expect(summary['IncomeBenefits.csv']['enrollment_aggregation']).to eq('dropped' => 6, 'repointed' => 2)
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
    project.reload.convert_to_aggregated!
    import_fixture(data_source)
  end

  after(:all) do
    GrdaWarehouse::Utility.clear!
    HmisCsvImporter::Utility.clear!
  end

  it 'soft-deletes records left on merged-away enrollments' do
    expect(live_income_benefit_ids('E-1')).to contain_exactly('IB-1-1', 'IB-3-3')
    live_on_merged_away = GrdaWarehouse::Hud::IncomeBenefit.where(PersonalID: 'C-1', EnrollmentID: ['E-2', 'E-3'])
    expect(live_on_merged_away).to be_empty
    expect(GrdaWarehouse::Hud::IncomeBenefit.with_deleted.find_by(IncomeBenefitsID: 'IB-2-1').DateDeleted).not_to be_nil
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
