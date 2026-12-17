###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Auto-migrating an older HMIS CSV upload to FY2026', type: :model do
  let(:data_source) { create(:source_data_source) }
  let(:work_dir) { Dir.mktmpdir }

  after { FileUtils.rm_rf(work_dir) }

  def import_fixture(fixture_dir)
    FileUtils.cp_r(fixture_dir, File.join(work_dir, 'source'))
    import_hmis_csv_fixture(work_dir, data_source: data_source, run_jobs: false)
  end

  def fixture_ids(fixture_dir, file, column)
    CSV.read(File.join(fixture_dir, file), headers: true).map { |row| row[column] }
  end

  {
    'FY2020' => 'spec/fixtures/files/importers/twenty_twenty/minimal',
    'FY2022' => 'spec/fixtures/files/importers/twenty_twenty_two/baseline',
    'FY2024' => 'spec/fixtures/files/importers/twenty_twenty_four/baseline',
  }.each do |label, fixture_dir|
    it "loads and imports a #{label} upload as FY2026" do
      import_fixture(fixture_dir)

      loader_log = HmisCsvImporter::Loader::LoaderLog.find_by!(data_source_id: data_source.id)
      importer_log = HmisCsvImporter::Importer::ImporterLog.find_by!(data_source_id: data_source.id)
      expect([loader_log.status, loader_log.version]).to eq(['loaded', '2026'])
      expect([importer_log.status, importer_log.version]).to eq(['complete', '2026'])
      expect(GrdaWarehouse::Hud::Client.where(data_source_id: data_source.id).pluck(:PersonalID)).
        to match_array(fixture_ids(fixture_dir, 'Client.csv', 'PersonalID'))
      expect(GrdaWarehouse::Hud::Project.where(data_source_id: data_source.id).pluck(:ProjectID)).
        to match_array(fixture_ids(fixture_dir, 'Project.csv', 'ProjectID'))
    end
  end
end
