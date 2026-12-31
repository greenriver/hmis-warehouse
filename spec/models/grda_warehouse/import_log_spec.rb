###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'

RSpec.describe GrdaWarehouse::ImportLog, type: :model do
  let(:import_log) { described_class.create!(data_source: create(:grda_warehouse_data_source)) }

  describe '#files' do
    it 'round-trips an Array value' do
      import_log.update!(files: [['HmisCsvTwentyTwentyFour::Loader::Enrollment', 'Enrollment.csv']])

      expect(import_log.reload.files).to eq([['HmisCsvTwentyTwentyFour::Loader::Enrollment', 'Enrollment.csv']])
    end

    it 'rejects a non-Array value' do
      expect { import_log.update!(files: 'not an array') }.to raise_error(ActiveRecord::SerializationTypeMismatch)
    end
  end

  describe '#import_errors' do
    it 'round-trips an Array value' do
      import_log.update!(import_errors: [{ 'message' => 'boom' }])

      expect(import_log.reload.import_errors).to eq([{ 'message' => 'boom' }])
    end

    it 'rejects a non-Array value' do
      expect { import_log.update!(import_errors: 'not an array') }.to raise_error(ActiveRecord::SerializationTypeMismatch)
    end
  end

  describe '#summary' do
    it 'round-trips the real nested counts Hash shape used by the importer drivers' do
      import_log.update!(summary: { 'Enrollment.csv' => { 'total_lines' => 10, 'total_errors' => 0 } })

      expect(import_log.reload.summary).to eq({ 'Enrollment.csv' => { 'total_lines' => 10, 'total_errors' => 0 } })
    end

    it 'rejects a non-Hash value' do
      expect { import_log.update!(summary: 'not a hash') }.to raise_error(ActiveRecord::SerializationTypeMismatch)
    end
  end

  describe 'a stopped import' do
    let(:data_source) { create(:grda_warehouse_data_source) }

    it 'shows Stopped and is not resumable when the importer was stopped' do
      importer_log = create(:hmis_csv_importer_log, data_source: data_source, status: 'cancelled', version: '2026')
      import = create(:grda_warehouse_import_log, data_source: data_source, importer_log_id: importer_log.id, completed_at: Time.current)

      expect(import.import_time).to eq('Stopped')
      expect(import.resumable?).to be(false)
    end

    it 'shows the duration for a completed import' do
      importer_log = create(:hmis_csv_importer_log, data_source: data_source, status: 'complete')
      import = create(:grda_warehouse_import_log, data_source: data_source, importer_log_id: importer_log.id, completed_at: Time.current)

      expect(import.import_time).to match(/ to /)
    end

    it 'reads a narrow select that omits the importer and loader log ids without raising' do
      importer_log = create(:hmis_csv_importer_log, data_source: data_source, status: 'cancelled')
      import = create(:grda_warehouse_import_log, data_source: data_source, importer_log_id: importer_log.id, completed_at: Time.current)
      narrow = described_class.select(:id, :data_source_id, :completed_at, :created_at, :updated_at).find(import.id)

      expect(narrow.stopped?).to be(false)
      expect(narrow.past_stop_cutoff?).to be(false)
      expect(narrow.import_time).to match(/ to /)
    end
  end

  describe 'selecting the job a stop applies to' do
    let(:data_source) { create(:grda_warehouse_data_source) }
    let(:upload) { create(:grda_warehouse_upload, data_source: data_source) }
    let(:importer_status) { 'cleaning' }
    let(:importer_log) { create(:hmis_csv_importer_log, data_source: data_source, status: importer_status, completed_at: nil) }
    let(:import) do
      create(:grda_warehouse_import_log, data_source: data_source, importer_log_id: importer_log.id, upload: upload, completed_at: nil)
    end
    let!(:job_row) do
      previous_adapter = ActiveJob::Base.queue_adapter
      ActiveJob::Base.queue_adapter = :delayed_job
      queued = Importing::HudZip::HmisAutoMigrateJob.perform_later(upload_id: upload.id, data_source_id: data_source.id)
      Delayed::Job.find(queued.provider_job_id).tap do |row|
        row.update!(locked_at: Time.current, locked_by: 'spec worker')
        upload.update!(delayed_job_id: row.id)
      end
    ensure
      ActiveJob::Base.queue_adapter = previous_adapter
    end

    it 'returns the running import job while the importer is before ingest' do
      expect(import.running_import_job).to eq(job_row)
      expect(import.past_stop_cutoff?).to be(false)
      expect(import.stoppable_job).to eq(job_row)
    end

    ['importing', 'complete'].each do |status|
      context "when the importer status is #{status}" do
        let(:importer_status) { status }

        it 'is past the cutoff and offers no stoppable job, though the job row is still running' do
          expect(import.running_import_job).to eq(job_row)
          expect(import.past_stop_cutoff?).to be(true)
          expect(import.stoppable_job).to be_nil
        end
      end
    end

    ['paused', 'cancelled'].each do |status|
      context "when the importer status is #{status}" do
        let(:importer_status) { status }

        it 'offers no stoppable job before the cutoff' do
          expect(import.past_stop_cutoff?).to be(false)
          expect(import.stoppable_job).to be_nil
        end
      end
    end

    it 'ignores a job row that has failed' do
      job_row.update!(failed_at: Time.current)

      expect(import.running_import_job).to be_nil
      expect(import.stoppable_job).to be_nil
    end

    it 'offers no stoppable job once a stop was requested, and reports the request' do
      job_row.update!(cancellation_requested_at: Time.current)

      expect(import.stop_requested?).to be(true)
      expect(import.stoppable_job).to be_nil
    end

    ['failed', 'cancelled'].each do |status|
      it "offers no stoppable job when the loader is #{status}" do
        loader_log = HmisCsvImporter::Loader::LoaderLog.create!(data_source_id: data_source.id, status: status, summary: {})
        import.update!(importer_log_id: nil, loader_log_id: loader_log.id)

        expect(import.stoppable_job).to be_nil
      end
    end

    it 'offers the job while the loader is still loading' do
      loader_log = HmisCsvImporter::Loader::LoaderLog.create!(data_source_id: data_source.id, status: 'loading', summary: {})
      import.update!(importer_log_id: nil, loader_log_id: loader_log.id)

      expect(import.stoppable_job).to eq(job_row)
    end
  end
end
