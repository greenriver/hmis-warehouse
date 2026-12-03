###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Combine Enrollments across the export range start', type: :model do
  fixture_root = 'drivers/hmis_csv_importer/spec/fixtures/files/twenty_twenty_six'

  before(:all) do
    GrdaWarehouse::Utility.clear!
    HmisCsvImporter::Utility.clear!
    @data_source = create(:unversioned_combined_enrollments_ds)
    create(:unversioned_combined_enrollment_project, data_source_id: @data_source.id)
    import_hmis_csv_fixture(
      "#{fixture_root}/combine_enrollments_across_range_initial",
      data_source: @data_source,
      version: 'AutoMigrate',
      run_jobs: false,
      stop_version: '2026',
    )
  end

  after(:all) do
    GrdaWarehouse::Utility.clear!
    HmisCsvImporter::Utility.clear!
  end

  def live_exits
    GrdaWarehouse::Hud::Exit.pluck(:EnrollmentID, :ExitID)
  end

  it 'stores one combined exit per group from the initial file' do
    expect(live_exits).to contain_exactly(['N-1', 'XN-2'], ['M-1', 'XM-2'], ['L-1', 'XL-1'])
  end

  # N-4 is not contiguous with N-3, so the N-1 group closes before the last C-1 enrollment.
  # C-3 has no later stay, so the L-1 group is emitted after the loop.
  describe 'after a 2023 import that extends the C-1 and C-3 groups and adds a later C-1 stay' do
    before(:all) do
      import_hmis_csv_fixture(
        "#{fixture_root}/combine_enrollments_across_range_update",
        data_source: @data_source,
        version: 'AutoMigrate',
        run_jobs: false,
        stop_version: '2026',
      )
    end

    it 'replaces the head enrollment exits and leaves groups outside the range alone' do
      expect(GrdaWarehouse::Hud::Enrollment.pluck(:EnrollmentID)).to contain_exactly('N-1', 'N-4', 'M-1', 'L-1')
      expect(live_exits).to contain_exactly(['N-1', 'XN-3'], ['N-4', 'XN-4'], ['M-1', 'XM-2'], ['L-1', 'XL-2'])
    end

    describe 'and the same file again' do
      before(:all) do
        import_hmis_csv_fixture(
          "#{fixture_root}/combine_enrollments_across_range_update",
          data_source: @data_source,
          version: 'AutoMigrate',
          run_jobs: false,
          stop_version: '2026',
        )
      end

      it 'keeps the head enrollment and its exit live' do
        expect(GrdaWarehouse::Hud::Enrollment.pluck(:EnrollmentID)).to contain_exactly('N-1', 'N-4', 'M-1', 'L-1')
        expect(live_exits).to contain_exactly(['N-1', 'XN-3'], ['N-4', 'XN-4'], ['M-1', 'XM-2'], ['L-1', 'XL-2'])
      end
    end
  end
end

RSpec.describe 'Combine Enrollments enabled after the earlier nights were imported', type: :model do
  fixture_root = 'drivers/hmis_csv_importer/spec/fixtures/files/twenty_twenty_six'

  before(:all) do
    GrdaWarehouse::Utility.clear!
    HmisCsvImporter::Utility.clear!
    @data_source = create(:unversioned_combined_enrollments_ds)
    @project = create(:unversioned_combined_enrollment_project, data_source_id: @data_source.id, combine_enrollments: false)
    import_hmis_csv_fixture(
      "#{fixture_root}/combine_enrollments_across_range_initial",
      data_source: @data_source,
      version: 'AutoMigrate',
      run_jobs: false,
      stop_version: '2026',
    )
    @project.update!(combine_enrollments: true)
    import_hmis_csv_fixture(
      "#{fixture_root}/combine_enrollments_across_range_update",
      data_source: @data_source,
      version: 'AutoMigrate',
      run_jobs: false,
      stop_version: '2026',
    )
  end

  after(:all) do
    GrdaWarehouse::Utility.clear!
    HmisCsvImporter::Utility.clear!
  end

  # The L stay is L-1 (initial file) then L-2 (update file); only seeding at import time
  # puts L-1 in the aggregate tables when the update file is processed.
  it 'merges the stay that spans both files into the first enrollment' do
    stay = GrdaWarehouse::Hud::Enrollment.where(data_source_id: @data_source.id, PersonalID: 'C-3')

    expect(stay.pluck(:EnrollmentID)).to eq(['L-1'])
    expect(stay.first.EntryDate).to eq(Date.new(2022, 12, 30))
    expect(stay.first.exit.ExitDate).to eq(Date.new(2023, 1, 5))
  end

  # N-2, M-1 and M-2 are outside the update's range, so the import leaves them as they were.
  it 'leaves no live enrollment for the members that arrived in the update file' do
    live_ids = GrdaWarehouse::Hud::Enrollment.where(data_source_id: @data_source.id).pluck(:EnrollmentID)

    expect(live_ids).to contain_exactly('L-1', 'N-1', 'N-2', 'N-4', 'M-1', 'M-2')
  end
end
