###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Stopping an HMIS CSV import', type: :model do
  full_fixture = 'drivers/hmis_csv_importer/spec/fixtures/files/twenty_twenty_six/enrollment_test_files'

  # A job whose delayed_jobs row is flagged for cancellation once stop_when returns true, so the
  # importer's checkpoints run the real ApplicationJob#check_cancellation! against the real flag.
  def build_stopping_job(&stop_when)
    job_class = Class.new(ApplicationJob) do
      self.queue_adapter = :delayed_job
      attr_accessor :stop_when

      def check_cancellation!
        Delayed::Job.where(id: provider_job_id, cancellation_requested_at: nil).update_all(cancellation_requested_at: Time.current) if stop_when.call
        super
      end
    end
    job_class.new.tap do |job|
      job.provider_job_id = Delayed::Job.create!(handler: '--- {}').id
      job.stop_when = stop_when
    end
  end

  def run_import(fixture, data_source, job)
    import_hmis_csv_fixture(fixture, data_source: data_source, version: 'AutoMigrate', run_jobs: false, stop_version: '2026', active_job: job)
  end

  def import_log_for(data_source)
    HmisCsvImporter::ImportLog.where(data_source_id: data_source.id).order(:id).last
  end

  context 'when the stop is requested before the loader reads any file' do
    let(:data_source) { create(:source_data_source) }
    let(:job) { build_stopping_job { true } }
    let(:notifier) { instance_double(ApplicationNotifier, ping: nil) }

    before { allow(ApplicationNotifier).to receive(:new).and_return(notifier) }

    it 'records the load as cancelled and writes nothing to the warehouse' do
      expect { run_import(full_fixture, data_source, job) }.to raise_error(ApplicationJob::JobCancelled)

      import_log = import_log_for(data_source)
      expect(import_log.loader_log.status).to eq('cancelled')
      expect(import_log.importer_log).to be_nil
      expect(import_log.completed_at).to be_within(1.minute).of(Time.current)
      expect(import_log.import_time).to eq('Stopped')
      expect(GrdaWarehouse::Hud::Client.where(data_source_id: data_source.id).count).to eq(0)
    end

    it 'points the upload at the running job so the import page can stop it' do
      expect { run_import(full_fixture, data_source, job) }.to raise_error(ApplicationJob::JobCancelled)

      expect(GrdaWarehouse::Upload.where(data_source_id: data_source.id).sole.delayed_job_id).to eq(job.provider_job_id)
    end

    it 'logs the stop with the job and upload ids' do
      allow(Rails.logger).to receive(:info).and_call_original

      expect { run_import(full_fixture, data_source, job) }.to raise_error(ApplicationJob::JobCancelled)

      upload_id = GrdaWarehouse::Upload.where(data_source_id: data_source.id).sole.id
      expect(Rails.logger).to have_received(:info).
        with("Import of data source #{data_source.id} stopped by request (upload #{upload_id}, job #{job.provider_job_id})")
    end

    it 'sends no exception notification for the stop' do
      expect { run_import(full_fixture, data_source, job) }.to raise_error(ApplicationJob::JobCancelled)

      expect(notifier).not_to have_received(:ping).with(anything, hash_including(:exception))
    end

    it 'still sends an exception notification when the import fails' do
      failing_job = build_stopping_job { raise ArgumentError, 'checkpoint failed' }

      expect { run_import(full_fixture, data_source, failing_job) }.to raise_error(ArgumentError, 'checkpoint failed')

      expect(notifier).to have_received(:ping).with('checkpoint failed', hash_including(:exception))
    end
  end
end
