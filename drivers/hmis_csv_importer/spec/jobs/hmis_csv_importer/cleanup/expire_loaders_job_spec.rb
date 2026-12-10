###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'
require_relative 'shared'

RSpec.describe HmisCsvImporter::Cleanup::ExpireLoadersJob, type: :model do
  include_context 'HmisCsvImporter cleanup context'
  it_behaves_like 'HmisCsvImporter cleanup record expiration'

  def records
    HmisCsvTwentyTwentyFour::Loader::Organization
  end

  def run_job(**options)
    default_options = {
      model_name: 'HmisCsvTwentyTwentyFour::Loader::Organization',
      dry_run: false,
    }
    HmisCsvImporter::Cleanup::ExpireLoadersJob.new.perform(**default_options.merge(options))
  end

  describe 'across active versions' do
    let(:base_time) { DateTime.current.beginning_of_hour }
    let(:fy2024_loader) { HmisCsvTwentyTwentyFour::Loader::Organization }
    let(:fy2026_loader) { HmisCsvTwentyTwentySix::Loader::Organization }

    before do
      [7, 6, 5].each { |days_ago| import_csv_records(run_at: base_time - days_ago.days, versions: ['2024', '2026']) }
    end

    it 'expires all but the newest row in each version' do
      newest_ids = [fy2024_loader, fy2026_loader].to_h { |klass| [klass, klass.maximum(:id)] }

      HmisCsvImporter::Cleanup::ExpireLoadersJob.new.perform(
        dry_run: false,
        retain_after_date: base_time + 10.years,
        retain_item_count: 1,
      )

      expect(fy2024_loader.pluck(:id)).to eq([newest_ids[fy2024_loader]])
      expect(fy2026_loader.pluck(:id)).to eq([newest_ids[fy2026_loader]])
    end
  end

  describe '#models' do
    let(:job) { described_class.new }

    it 'includes loader classes from all active versions (>= 2024)' do
      models = job.send(:models)
      expect(models).to include(HmisCsvTwentyTwentyFour::Loader::Organization)
      expect(models).to include(HmisCsvTwentyTwentySix::Loader::Organization)
    end

    it 'excludes loader classes from frozen legacy versions (< 2024)' do
      models = job.send(:models)
      expect(models).not_to include(HmisCsvTwentyTwenty::Loader::Organization)
      expect(models).not_to include(HmisCsvTwentyTwentyTwo::Loader::Organization)
    end

    it 'never expires Export or Project tables' do
      models = job.send(:models)
      expect(models).not_to include(HmisCsvTwentyTwentyFour::Loader::Export)
      expect(models).not_to include(HmisCsvTwentyTwentyFour::Loader::Project)
      expect(models).not_to include(HmisCsvTwentyTwentySix::Loader::Export)
      expect(models).not_to include(HmisCsvTwentyTwentySix::Loader::Project)
    end

    it 'raises if an active-version module does not implement expiring_loader_classes' do
      stub_module = Module.new
      stub_const('StubDataLake2028', stub_module)
      allow(Rails.application.config).to receive(:hmis_data_lakes).and_return(
        Rails.application.config.hmis_data_lakes.merge('2028' => 'StubDataLake2028'),
      )
      expect { job.send(:models) }.to raise_error(/StubDataLake2028.*expiring_loader_classes/)
    end
  end
end
