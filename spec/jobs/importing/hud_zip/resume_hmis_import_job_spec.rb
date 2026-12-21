###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'

module Importing
  module HudZip
    RSpec.describe ResumeHmisImportJob, type: :job do
      let!(:data_source) { create(:grda_warehouse_data_source) }
      let!(:loader_log) do
        HmisCsvImporter::Loader::LoaderLog.create!(data_source_id: data_source.id, status: :loaded, summary: {}, version: '2024')
      end
      let!(:importer_log) { create(:hmis_csv_importer_log, data_source: data_source, status: 'resuming', completed_at: nil) }
      let!(:import) do
        create(:grda_warehouse_import_log, data_source: data_source, importer_log_id: importer_log.id, loader_log_id: loader_log.id, completed_at: paused_at)
      end
      let(:paused_at) { 2.days.ago.change(usec: 0) }
      let(:lock_name) { GrdaWarehouse::DataSource.import_advisory_lock_name(data_source.id) }
      let(:importer_class) { class_double('HmisCsvImporter::Importer::Importer').as_stubbed_const }
      let(:importer) { instance_double('HmisCsvImporter::Importer::Importer') }

      before do
        allow(importer_class).to receive(:new).with(loader_id: loader_log.id, data_source_id: data_source.id).and_return(importer)
        allow(importer).to receive(:importer_log=)
        allow(importer).to receive(:active_job=)
        allow(importer).to receive(:resume!)
      end

      it 'clears the import completed_at and resumes while holding the data source import lock' do
        lock_held_during_resume = nil
        completed_at_during_resume = :not_resumed
        allow(importer).to receive(:resume!) do
          lock_held_during_resume = GrdaWarehouse::DataSource.advisory_lock_exists?(lock_name)
          completed_at_during_resume = import.reload.completed_at
        end

        described_class.perform_now(import_id: import.id)

        expect(lock_held_during_resume).to be(true)
        expect(completed_at_during_resume).to be_nil
      end

      it 'hands itself to the importer' do
        job = described_class.new(import_id: import.id)
        job.perform_now
        expect(importer).to have_received(:active_job=).with(job)
      end

      it 'sets the import completed_at and releases the lock when the resume is stopped' do
        allow(importer).to receive(:resume!) do
          importer_log.update!(status: 'cancelled')
          raise ApplicationJob::JobCancelled, 'Job 1 cancelled'
        end

        described_class.perform_now(import_id: import.id)

        expect(import.reload.completed_at).to be_within(1.minute).of(Time.current)
        expect(GrdaWarehouse::DataSource.advisory_lock_exists?(lock_name)).to be(false)
        expect(importer_log.reload.status).to eq('cancelled')
      end

      it 'puts the importer log back to paused when a cancel discards the job before it resumes' do
        allow(described_class).to receive(:queue_adapter_name).and_return('delayed_job')
        cancelled_row = Delayed::Job.create!(handler: '--- {}', cancellation_requested_at: Time.current)
        job = described_class.new(import_id: import.id)
        job.provider_job_id = cancelled_row.id

        job.perform_now

        expect(importer).not_to have_received(:resume!)
        expect(importer_log.reload.status).to eq('paused')
        expect(import.reload.completed_at).to eq(paused_at)
      end

      it 'replaces the upload job id with the running resume job before the resume starts' do
        stale_row = Delayed::Job.create!(handler: '--- {}')
        upload = create(:grda_warehouse_upload, data_source: data_source, delayed_job_id: stale_row.id)
        import.update!(upload: upload)
        queued_row = Delayed::Job.create!(handler: '--- {}')
        job = described_class.new(import_id: import.id)
        job.provider_job_id = queued_row.id
        claimed_during_resume = nil
        allow(importer).to receive(:resume!) { claimed_during_resume = upload.reload.delayed_job_id }

        job.perform_now

        expect(claimed_during_resume).to eq(queued_row.id)
      end

      it 'sets the import completed_at when the resumed import completes' do
        allow(importer).to receive(:resume!) { importer_log.update!(status: 'complete', completed_at: Time.current) }

        described_class.perform_now(import_id: import.id)

        expect(import.reload.completed_at).to be_within(1.minute).of(Time.current)
      end

      it 'leaves the import completed_at empty when the resume does not complete' do
        allow(importer).to receive(:resume!) { importer_log.update!(status: 'importing') }

        described_class.perform_now(import_id: import.id)

        expect(import.reload.completed_at).to be_nil
      end

      it 'requeues instead of resuming while another import of the data source holds the lock' do
        allow(GrdaWarehouse::DataSource).to receive(:with_advisory_lock).and_call_original
        allow(GrdaWarehouse::DataSource).to receive(:with_advisory_lock).with(lock_name, timeout_seconds: 60).and_return(false)
        job = described_class.new(import_id: import.id)
        allow(job).to receive(:requeue_at)

        job.perform_now

        expect(importer).not_to have_received(:resume!)
        expect(job).to have_received(:requeue_at).with(be_within(1.minute).of(described_class::WAIT_MINUTES.minutes.from_now), anything)
        expect(importer_log.reload.status).to eq('resuming')
        expect(import.reload.completed_at).to eq(paused_at)
      end

      it 'keeps the import completed_at and does not resume when the importer log is no longer resuming' do
        importer_log.update!(status: 'paused')

        described_class.perform_now(import_id: import.id)

        expect(importer).not_to have_received(:resume!)
        expect(import.reload.completed_at).to eq(paused_at)
      end

      it 'resumes when a later import for the data source has completed' do
        create(:hmis_csv_importer_log, data_source: data_source, status: 'complete')

        described_class.perform_now(import_id: import.id)

        expect(importer).to have_received(:resume!)
      end
    end
  end
end
