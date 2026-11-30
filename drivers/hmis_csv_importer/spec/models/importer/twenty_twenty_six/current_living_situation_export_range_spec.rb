###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'HMIS CSV import of current living situations outside the export range', type: :model do
  def fixture_dir(name)
    "drivers/hmis_csv_importer/spec/fixtures/files/twenty_twenty_six/#{name}"
  end

  def import(name, **options)
    import_hmis_csv_fixture(fixture_dir(name), data_source: @data_source, version: 'AutoMigrate', run_jobs: false, stop_version: '2026', **options)
  end

  def import_both(factory)
    HmisCsvImporter::Utility.clear!
    GrdaWarehouse::Utility.clear!
    @data_source = create(factory)
    import('cls_export_range_initial')
    import('cls_export_range_update')
  end

  def live_ids
    GrdaWarehouse::Hud::CurrentLivingSituation.where(data_source_id: @data_source.id).pluck(:CurrentLivingSitID)
  end

  def deleted_ids
    GrdaWarehouse::Hud::CurrentLivingSituation.only_deleted.where(data_source_id: @data_source.id).pluck(:CurrentLivingSitID)
  end

  after(:all) do
    HmisCsvImporter::Utility.clear!
    GrdaWarehouse::Utility.clear!
  end

  context 'with the extension enabled' do
    before(:all) { import_both(:importer_keep_cls_outside_export_range_ds) }

    it 'soft-deletes only the unsent row dated on or after ExportStartDate' do
      expect(deleted_ids).to contain_exactly('CLS-START')
    end

    it 'keeps rows dated before ExportStartDate or after ExportEndDate, and rows the file sent' do
      expect(live_ids).to contain_exactly('CLS-BEFORE', 'CLS-PRE-SENT', 'CLS-KEPT', 'CLS-NEW', 'CLS-AFTER')
    end

    it 'updates a row dated before ExportStartDate when the file sends it' do
      expect(
        GrdaWarehouse::Hud::CurrentLivingSituation.with_deleted.where(data_source_id: @data_source.id, CurrentLivingSitID: 'CLS-PRE-SENT').pluck(:LocationDetails),
      ).to eq(['new'])
    end

    it 'reports one removed CurrentLivingSituation row for the second import' do
      expect(HmisCsvImporter::Importer::ImporterLog.order(:id).last.summary['CurrentLivingSituation.csv']['removed']).to eq(1)
    end
  end

  context 'with the extension enabled and change-count notifications on, in a dry run' do
    before(:all) do
      HmisCsvImporter::Utility.clear!
      GrdaWarehouse::Utility.clear!
      @data_source = create(:importer_keep_cls_outside_export_range_ds)
      import('cls_export_range_initial')
      # A nonzero error_percent_threshold turns on precalculate_change_counts without pausing on errors
      create(:import_threshold, data_source: @data_source, pause_on_error_threshold: false, error_percent_threshold: 1, error_count_min_threshold: 1)
      import('cls_export_range_update', dry_run: true)
    end

    it 'counts only the in-range removal before ingest' do
      expect(HmisCsvImporter::Importer::ImporterLog.order(:id).last.summary['CurrentLivingSituation.csv']['removed']).to eq(1)
    end

    it 'counts only the new row as added, not the sent pre-range row' do
      expect(HmisCsvImporter::Importer::ImporterLog.order(:id).last.summary['CurrentLivingSituation.csv']['added']).to eq(1)
    end
  end

  context 'with the extension enabled, when an older export is imported after a newer one' do
    before(:all) do
      import_both(:importer_keep_cls_outside_export_range_ds)
      import('cls_export_range_stale')
    end

    it 'keeps the newer warehouse copy of a sent row dated before ExportStartDate' do
      expect(
        GrdaWarehouse::Hud::CurrentLivingSituation.where(data_source_id: @data_source.id, CurrentLivingSitID: 'CLS-PRE-SENT').pluck(:LocationDetails),
      ).to eq(['new'])
    end
  end

  context 'without the extension' do
    before(:all) { import_both(:importer_dont_cleanup_ds) }

    it 'soft-deletes unsent rows dated before ExportStartDate as well' do
      expect(deleted_ids).to contain_exactly('CLS-BEFORE', 'CLS-START')
    end
  end
end
