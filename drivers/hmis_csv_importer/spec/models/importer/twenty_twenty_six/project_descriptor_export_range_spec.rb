###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'HMIS CSV import of dated project-level files outside the export range', type: :model do
  FILES = {
    'Inventory.csv' => { klass: GrdaWarehouse::Hud::Inventory, key: :InventoryID, prefix: 'INV', column: :BedInventory, new_value: 7 },
    'Funder.csv' => { klass: GrdaWarehouse::Hud::Funder, key: :FunderID, prefix: 'FUN', column: :GrantID, new_value: 'new' },
    'HMISParticipation.csv' => { klass: GrdaWarehouse::Hud::HmisParticipation, key: :HMISParticipationID, prefix: 'HMISP', column: :HMISParticipationType, new_value: 0 },
    'CEParticipation.csv' => { klass: GrdaWarehouse::Hud::CeParticipation, key: :CEParticipationID, prefix: 'CEP', column: :AccessPoint, new_value: 1 },
  }.freeze

  def fixture_dir(name)
    "drivers/hmis_csv_importer/spec/fixtures/files/twenty_twenty_six/#{name}"
  end

  def import(name, **options)
    import_hmis_csv_fixture(fixture_dir(name), data_source: @data_source, version: 'AutoMigrate', run_jobs: false, stop_version: '2026', **options)
  end

  def last_summary
    HmisCsvImporter::Importer::ImporterLog.order(:id).last.summary
  end

  after(:all) do
    HmisCsvImporter::Utility.clear!
    GrdaWarehouse::Utility.clear!
  end

  context 'with a full import followed by a narrower-range import' do
    before(:all) do
      HmisCsvImporter::Utility.clear!
      GrdaWarehouse::Utility.clear!
      @data_source = create(:importer_dont_cleanup_ds)
      import('project_descriptor_export_range_initial')
      import('project_descriptor_export_range_update')
    end

    FILES.each do |file, config|
      describe file do
        let(:scope) { config[:klass].with_deleted.where(data_source_id: @data_source.id) }

        it 'keeps rows that ended before ExportStartDate or start after ExportEndDate' do
          prefix = config[:prefix]
          expect(scope.without_deleted.pluck(config[:key])).to contain_exactly(
            "#{prefix}-BEFORE", "#{prefix}-NOSTART", "#{prefix}-AFTER", "#{prefix}-PRE-SENT", "#{prefix}-KEPT"
          )
        end

        it 'soft-deletes unsent rows that overlap the export range, including both edges and open rows' do
          prefix = config[:prefix]
          expect(config[:klass].only_deleted.where(data_source_id: @data_source.id).pluck(config[:key])).to contain_exactly(
            "#{prefix}-START-EDGE", "#{prefix}-END-EDGE", "#{prefix}-OPEN", "#{prefix}-NOSTART-IN"
          )
        end

        it 'updates a pre-range row the file sends' do
          value = scope.find_by(config[:key] => "#{config[:prefix]}-PRE-SENT")[config[:column]]
          expect(value.to_s).to eq(config[:new_value].to_s)
        end

        it 'reports four removed rows' do
          expect(last_summary[file]['removed']).to eq(4)
        end
      end
    end
  end

  context 'with change-count notifications on, in a dry run' do
    before(:all) do
      HmisCsvImporter::Utility.clear!
      GrdaWarehouse::Utility.clear!
      @data_source = create(:importer_dont_cleanup_ds)
      import('project_descriptor_export_range_initial')
      # A nonzero error_percent_threshold turns on precalculate_change_counts without pausing on errors
      create(:import_threshold, data_source: @data_source, pause_on_error_threshold: false, error_percent_threshold: 1, error_count_min_threshold: 1)
      import('project_descriptor_export_range_update', dry_run: true)
    end

    FILES.each_key do |file|
      it "counts only the in-range removals of #{file} before ingest" do
        expect(last_summary[file]['removed']).to eq(4)
      end
    end
  end
end
