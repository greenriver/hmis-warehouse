###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'

RSpec.describe HmisCsvImporter::Loader::Loader, type: :model do
  let(:data_source) { create(:grda_warehouse_data_source, source_id: 'MA-500') }
  let(:import_log) { HmisCsvImporter::ImportLog.create!(data_source: data_source) }
  let(:fixture_dir) { 'drivers/hmis_csv_importer/spec/fixtures/files/twenty_twenty_six/source' }
  let(:csv_dir) { Dir.mktmpdir('source-id-mismatch').tap { |dir| FileUtils.cp_r("#{fixture_dir}/.", dir) } }
  let(:staged_clients) { HmisCsvTwentyTwentySix::Loader::Client.where(data_source_id: data_source.id) }

  after(:each) { FileUtils.remove_entry(csv_dir) if File.exist?(csv_dir) }

  # Rewrites the SourceID cell of the fixture's one-row Export.csv.
  def write_export_source_id(value)
    path = File.join(csv_dir, 'Export.csv')
    table = CSV.read(path, headers: true)
    table[0]['SourceID'] = value
    File.write(path, table.to_csv)
  end

  # Leaves source_id_override out unless a test passes it, so the mismatch
  # tests run against the Loader's default.
  def build_loader(**options)
    described_class.new(
      data_source_id: data_source.id,
      file_path: csv_dir,
      remove_files: false,
      **options,
    )
  end

  def run_import(**options)
    build_loader(**options).tap { |loader| loader.import!(import_log) }
  end

  def mismatch_message(file_id)
    "Import stopped: SourceID '#{file_id}' in Export.csv does not match SourceID 'MA-500' on the data source. No data was loaded."
  end

  describe 'Export.csv SourceID that does not match the data source' do
    it 'records the mismatch on the import log and loads nothing' do
      write_export_source_id('MA-999')

      loader = run_import

      expect(loader.loader_log.reload.status).to eq('failed')
      expect(import_log.reload.import_errors).to eq([{ 'message' => mismatch_message('MA-999') }])
      expect(loader.loader_log.summary['Export.csv']).to eq(
        'total_lines' => 1,
        'lines_loaded' => 0,
        'total_errors' => 1,
        'total_discarded' => 0,
      )
      expect(loader.loader_log.load_errors.pluck(:file_name, :details)).to contain_exactly(['Export.csv', mismatch_message('MA-999')])
      expect(staged_clients.count).to eq(0)
    end

    it 'names a blank SourceID as (blank)' do
      write_export_source_id(nil)

      run_import

      expect(import_log.reload.import_errors).to eq([{ 'message' => mismatch_message('(blank)') }])
    end

    it 'truncates a long SourceID in the stored message' do
      write_export_source_id('X' * 500)

      run_import

      message = import_log.reload.import_errors.first['message']
      expect(message).to include("SourceID '#{'X' * 61}...' in Export.csv")
      expect(message).not_to include('X' * 65)
    end
  end

  # Loader#initialize reads Export.csv to detect the CSV version, so the file can
  # only be missing at load time if it disappears after the loader is built.
  describe 'Export.csv removed after the loader is built' do
    it 'records the failure on the import log and loads nothing' do
      loader = build_loader
      FileUtils.rm(File.join(csv_dir, 'Export.csv'))

      loader.import!(import_log)

      expect(loader.loader_log.reload.status).to eq('failed')
      expect(import_log.reload.import_errors).to eq([{ 'message' => 'Import stopped: Export.csv was missing or invalid. No data was loaded.' }])
      expect(staged_clients.count).to eq(0)
    end
  end

  describe 'Export.csv SourceID that matches the data source' do
    it 'loads the files and records no import errors' do
      write_export_source_id('ma-500')

      loader = run_import

      expect(loader.loader_log.reload.status).to eq('loaded')
      expect(import_log.reload.import_errors).to eq([])
      expect(staged_clients.count).to be > 0
    end

    it 'keeps exception text out of the import errors when loading fails' do
      write_export_source_id('MA-500')
      loader = build_loader
      allow(loader).to receive(:load_source_files!).and_raise(RuntimeError, 'sentinel-internal-detail')

      expect { loader.import!(import_log) }.to raise_error(RuntimeError, 'sentinel-internal-detail')

      expect(loader.loader_log.reload.status).to eq('failed')
      expect(import_log.reload.import_errors.to_s).not_to include('sentinel-internal-detail')
    end
  end

  describe 'Export.csv SourceID that does not match, with the override set' do
    it 'loads the files and records no import errors' do
      write_export_source_id('MA-999')

      loader = run_import(source_id_override: true)

      expect(loader.loader_log.reload.status).to eq('loaded')
      expect(import_log.reload.import_errors).to eq([])
      expect(staged_clients.count).to be > 0
    end
  end
end
