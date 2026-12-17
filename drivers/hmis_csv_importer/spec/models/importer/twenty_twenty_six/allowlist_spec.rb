###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'

RSpec.describe HmisCsvImporter, type: :model do
  after(:all) do
    HmisCsvImporter::Utility.clear!
    GrdaWarehouse::Utility.clear!
  end

  describe 'When importing enrollments with one allowed project' do
    before(:all) do
      HmisCsvImporter::Utility.clear!
      GrdaWarehouse::Utility.clear!

      @data_source = GrdaWarehouse::DataSource.create(name: 'Green River', short_name: 'GR', source_type: :sftp)
      GrdaWarehouse::WhitelistedProjectsForClients.delete_all
      GrdaWarehouse::WhitelistedProjectsForClients.create(ProjectID: 'ALLOW', data_source_id: @data_source.id)

      import_hmis_csv_fixture(
        'drivers/hmis_csv_importer/spec/fixtures/files/twenty_twenty_six/allowed_projects',
        version: 'AutoMigrate',
        data_source: @data_source,
        run_jobs: false,
        allowed_projects: true,
        stop_version: '2026',
      )
    end

    it 'the database will have two source clients' do
      expect(GrdaWarehouse::Hud::Client.source.count).to eq(2)
    end

    it 'the database will have fourteen enrollments' do
      expect(GrdaWarehouse::Hud::Enrollment.count).to eq(14)
    end

    it 'the database will not include third client' do
      expect(GrdaWarehouse::Hud::Client.source.pluck(:PersonalID)).not_to include('C-3')
    end

    describe 'when importing updated enrollment data with an allowlist' do
      before(:all) do
        import_hmis_csv_fixture(
          'drivers/hmis_csv_importer/spec/fixtures/files/twenty_twenty_six/allowed_projects',
          version: 'AutoMigrate',
          data_source: @data_source,
          run_jobs: false,
          allowed_projects: true,
          stop_version: '2026',
        )
      end

      it 'it doesn\'t add additional clients' do
        expect(GrdaWarehouse::Hud::Client.source.count).to eq(2)
      end

      it 'the database will not include third client' do
        expect(GrdaWarehouse::Hud::Client.source.pluck(:PersonalID)).not_to include('C-3')
      end
    end
  end # end describe enrollments
end
