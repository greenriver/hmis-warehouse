###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Fix any source indicators', type: :model do
  after(:all) do
    HmisCsvImporter::Utility.clear!
    GrdaWarehouse::Utility.clear!
  end

  def indicators(id)
    ib = GrdaWarehouse::Hud::IncomeBenefit.find_by(IncomeBenefitsID: id)
    [ib.IncomeFromAnySource, ib.BenefitsFromAnySource, ib.InsuranceFromAnySource]
  end

  def staging_class
    HmisCsvTwentyTwentySix.importable_file_class('IncomeBenefits')
  end

  def all_cleanups
    [
      'HmisCsvImporter::HmisCsvCleanup::FixIncomeFromAnySource',
      'HmisCsvImporter::HmisCsvCleanup::FixBenefitsFromAnySource',
      'HmisCsvImporter::HmisCsvCleanup::FixInsuranceFromAnySource',
    ]
  end

  def total_then_income_cleanups
    # The total cleanup is listed first so the example proves run_order, not stored order, decides.
    [
      'HmisCsvImporter::HmisCsvCleanup::FixMissingTotalMonthlyIncome',
      'HmisCsvImporter::HmisCsvCleanup::FixIncomeFromAnySource',
    ]
  end

  describe 'without cleanups' do
    before(:all) do
      travel_to Time.local(2020, 1, 15) do
        setup(cleanups: [])
      end
    end

    it 'imports indicators as sent' do
      expect(indicators('IB-1')).to eq([0, 0, nil])
    end
  end

  describe 'with all three cleanups' do
    before(:all) do
      travel_to Time.local(2020, 1, 15) do
        setup(cleanups: all_cleanups)
      end
    end

    it 'sets each indicator to 1 when one of its sources is 1' do
      expect(indicators('IB-1')).to eq([1, 1, 1])
    end

    it 'leaves indicators alone when no source is 1 or the indicator is already 1' do
      expect([indicators('IB-2'), indicators('IB-3')]).to eq([[0, 0, 0], [1, 1, 1]])
    end

    it 'leaves IncomeFromAnySource alone when the Yes source amount is 0.00' do
      expect(indicators('IB-4').first).to eq(0)
    end

    it 'does not change staging rows from another import' do
      other = staging_class.find_by(IncomeBenefitsID: 'IB-OTHER')
      expect(other.IncomeFromAnySource).to eq(0)
    end

    it 'refreshes the staging source_hash' do
      staging_row = staging_class.
        where(IncomeBenefitsID: 'IB-1').
        order(importer_log_id: :desc).
        first
      expect(staging_row.InsuranceFromAnySource).to eq(1)
      expect { staging_row.set_source_hash }.not_to change(staging_row, :source_hash)
    end
  end

  describe 'with only the insurance cleanup' do
    before(:all) do
      travel_to Time.local(2020, 1, 15) do
        setup(cleanups: ['HmisCsvImporter::HmisCsvCleanup::FixInsuranceFromAnySource'])
      end
    end

    it 'sets only InsuranceFromAnySource' do
      expect(indicators('IB-1')).to eq([0, 0, 1])
    end
  end

  describe 'with the total income cleanup listed before the income cleanup' do
    before(:all) do
      travel_to Time.local(2020, 1, 15) do
        setup(cleanups: total_then_income_cleanups)
      end
    end

    it 'fixes IncomeFromAnySource first, so the total is filled in' do
      ib = GrdaWarehouse::Hud::IncomeBenefit.find_by(IncomeBenefitsID: 'IB-1')
      expect([ib.IncomeFromAnySource, ib.TotalMonthlyIncome.to_i]).to eq([1, 50])
    end

    it 'does not change benefits or insurance indicators' do
      expect(indicators('IB-1')).to eq([1, 0, nil])
    end
  end

  def setup(cleanups:)
    GrdaWarehouse::Utility.clear!
    import_cleanups = cleanups.any? ? { 'IncomeBenefit' => cleanups } : {}
    @data_source = create(:fix_any_source_indicators, import_cleanups: import_cleanups)
    create_other_import_staging_row(@data_source)
    import_hmis_csv_fixture(
      'drivers/hmis_csv_importer/spec/fixtures/files/twenty_twenty_six/fix_any_source_indicators',
      data_source: @data_source,
      version: 'AutoMigrate',
      run_jobs: false,
      stop_version: '2026',
    )
  end

  def create_other_import_staging_row(data_source)
    other_log = HmisCsvImporter::Importer::ImporterLog.create!(data_source: data_source, summary: {})
    staging_class.create!(
      IncomeBenefitsID: 'IB-OTHER',
      EnrollmentID: 'E-1',
      PersonalID: 'C-1',
      IncomeFromAnySource: 0,
      Earned: 1,
      EarnedAmount: '50',
      data_source_id: data_source.id,
      importer_log_id: other_log.id,
      pre_processed_at: Time.current,
      source_id: 0,
      source_type: 'HmisCsvTwentyTwentySix::Loader::IncomeBenefit',
    )
  end
end
