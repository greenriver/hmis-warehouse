###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'

# Sets cancellation_requested_at on stop_row_id's delayed_jobs row when the importer enters
# stop_at, before the original method runs. The prepend applies to every spec loaded in the same
# process, so each override calls straight through while stop_row_id is nil.
module StopImportSpecHook
  mattr_accessor :stop_row_id, :stop_at, :cutoff_seen, :analyze_calls, :notified

  def self.active? = stop_row_id.present?

  def self.request_stop(point)
    return unless stop_row_id && stop_at == point

    Delayed::Job.where(id: stop_row_id).update_all(cancellation_requested_at: Time.current)
  end

  private def pass_stop_cutoff!(status)
    return super unless StopImportSpecHook.active?

    StopImportSpecHook.request_stop(:importing_cutoff) if status == :importing
    super
  end

  # import! analyzes tables twice; the second call is the last phase before the stop cutoff.
  private def analyze_tables
    return super unless StopImportSpecHook.active?

    super
    StopImportSpecHook.analyze_calls = StopImportSpecHook.analyze_calls.to_i + 1
    StopImportSpecHook.request_stop(:last_analyze_tables) if StopImportSpecHook.analyze_calls == 2
  end

  private def notify_of_import_status
    return super unless StopImportSpecHook.active?

    StopImportSpecHook.notified = true
    StopImportSpecHook.request_stop(:notify_of_import_status)
    super
  end

  def pause_import
    return super unless StopImportSpecHook.active?

    StopImportSpecHook.request_stop(:pause_import)
    super
  end

  def mark_tree_as_dead
    return super unless StopImportSpecHook.active?

    StopImportSpecHook.cutoff_seen = GrdaWarehouse::ImportLog.where(data_source_id: @data_source.id).order(:id).last.past_stop_cutoff?
    StopImportSpecHook.request_stop(:mark_tree_as_dead)
    super
  end
end
HmisCsvImporter::Importer::Importer.prepend(StopImportSpecHook)

RSpec.describe 'Stopping an HMIS CSV import', type: :model do
  full_fixture = 'drivers/hmis_csv_importer/spec/fixtures/files/twenty_twenty_six/enrollment_test_files'
  subset_fixture = 'drivers/hmis_csv_importer/spec/fixtures/files/twenty_twenty_six/enrollment_test_files_subset'
  removed_enrollment_id = '559123' # in scope in the full fixture, absent from the subset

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

  def importer_logs_for(data_source_id)
    HmisCsvImporter::Importer::ImporterLog.without_phase_metrics.where(data_source_id: data_source_id)
  end

  def run_import_capturing_stop(fixture, data_source, job)
    run_import(fixture, data_source, job)
    nil
  rescue ApplicationJob::JobCancelled => e
    e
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

  shared_context 'with a clean warehouse' do
    before(:all) do
      HmisCsvImporter::Utility.clear!
      GrdaWarehouse::Utility.clear!
      @data_source = FactoryBot.create(:source_data_source)
    end

    after(:all) do
      StopImportSpecHook.stop_at = nil
      StopImportSpecHook.stop_row_id = nil
      StopImportSpecHook.cutoff_seen = nil
      StopImportSpecHook.analyze_calls = nil
      StopImportSpecHook.notified = nil
      Delayed::Job.where(id: @job.provider_job_id).delete_all
      HmisCsvImporter::Utility.clear!
      GrdaWarehouse::Utility.clear!
    end
  end

  context 'when the stop is requested during pre-processing batches' do
    include_context 'with a clean warehouse'

    before(:all) do
      ds_id = @data_source.id
      @job = build_stopping_job { importer_logs_for(ds_id).where(status: 'pre_processing').exists? }
      @error = run_import_capturing_stop(full_fixture, @data_source, @job)
    end

    it 'stops at the next pre-process batch and records the importer log as cancelled' do
      import_log = import_log_for(@data_source)
      expect(@error).to be_a(ApplicationJob::JobCancelled)
      expect(import_log.importer_log.status).to eq('cancelled')
      expect(import_log.completed_at).to be_within(1.minute).of(Time.current)
      expect(import_log.upload.import_time).to eq('Stopped')
    end

    it 'writes nothing to the warehouse, not even the export row' do
      expect(GrdaWarehouse::Hud::Export.where(data_source_id: @data_source.id).count).to eq(0)
      expect(GrdaWarehouse::Hud::Enrollment.where(data_source_id: @data_source.id).count).to eq(0)
    end
  end

  context 'when the stop is requested during aggregation' do
    include_context 'with a clean warehouse'

    before(:all) do
      ds_id = @data_source.id
      @job = build_stopping_job { importer_logs_for(ds_id).where(status: 'aggregating').exists? }
      @error = run_import_capturing_stop(full_fixture, @data_source, @job)
    end

    it 'stops at the next phase and writes nothing to the warehouse' do
      expect(@error).to be_a(ApplicationJob::JobCancelled)
      expect(import_log_for(@data_source).importer_log.status).to eq('cancelled')
      expect(GrdaWarehouse::Hud::Export.where(data_source_id: @data_source.id).count).to eq(0)
      expect(GrdaWarehouse::Hud::Enrollment.where(data_source_id: @data_source.id).count).to eq(0)
    end
  end

  context 'when the stop is requested between loader files' do
    include_context 'with a clean warehouse'

    # The first check runs before the file loop; the third is the one before the second file.
    before(:all) do
      checks = 0
      @job = build_stopping_job { (checks += 1) == 3 }
      @error = run_import_capturing_stop(full_fixture, @data_source, @job)
    end

    it 'stops the load before the importer starts' do
      import_log = import_log_for(@data_source)
      expect(@error).to be_a(ApplicationJob::JobCancelled)
      expect(import_log.loader_log.status).to eq('cancelled')
      expect(import_log.importer_log).to be_nil
      expect(GrdaWarehouse::Hud::Client.where(data_source_id: @data_source.id).count).to eq(0)
    end
  end

  context 'when the stop is requested part way through pre-processing' do
    let(:data_source) { create(:source_data_source) }
    let(:job) { build_stopping_job { HmisCsvTwentyTwentySix::Importer::Client.exists? } }

    before do
      stub_const('HmisCsvImporter::Importer::Importer::SELECT_BATCH_SIZE', 1)
      stub_const('HmisCsvImporter::Importer::Importer::INSERT_BATCH_SIZE', 1)
    end

    it 'stops after the first batch of a file and records the importer log as cancelled' do
      expect { run_import(full_fixture, data_source, job) }.to raise_error(ApplicationJob::JobCancelled)

      expect(import_log_for(data_source).loader_log.summary['Client.csv']['lines_loaded']).to eq(3)
      expect(HmisCsvTwentyTwentySix::Importer::Client.count).to eq(1)
      expect(HmisCsvTwentyTwentySix::Importer::Enrollment.exists?).to be(false)
      expect(import_log_for(data_source).importer_log.status).to eq('cancelled')
    end

    it 'writes nothing to the warehouse' do
      expect { run_import(full_fixture, data_source, job) }.to raise_error(ApplicationJob::JobCancelled)

      expect(GrdaWarehouse::Hud::Client.where(data_source_id: data_source.id).count).to eq(0)
      expect(GrdaWarehouse::Hud::Enrollment.where(data_source_id: data_source.id).count).to eq(0)
    end
  end

  context 'when the stop is requested as ingest is about to start on a re-import' do
    include_context 'with a clean warehouse'

    before(:all) do
      import_hmis_csv_fixture(full_fixture, data_source: @data_source, version: 'AutoMigrate', run_jobs: false, stop_version: '2026')
      @enrollment_count_after_first_import = GrdaWarehouse::Hud::Enrollment.where(data_source_id: @data_source.id).count
      @job = build_stopping_job { false }
      StopImportSpecHook.notified = nil
      StopImportSpecHook.stop_at = :importing_cutoff
      StopImportSpecHook.stop_row_id = @job.provider_job_id
      @error = run_import_capturing_stop(subset_fixture, @data_source, @job)
    end

    it 'stops before ingest and before notifications, and records the importer log as cancelled' do
      expect(@error).to be_a(ApplicationJob::JobCancelled)
      expect(import_log_for(@data_source).importer_log.status).to eq('cancelled')
      expect(StopImportSpecHook.notified).to be_nil
    end

    it 'leaves the warehouse as the first import left it' do
      expect(GrdaWarehouse::Hud::Enrollment.where(data_source_id: @data_source.id, EnrollmentID: removed_enrollment_id).count).to eq(1)
      expect(GrdaWarehouse::Hud::Export.where(data_source_id: @data_source.id).count).to eq(1)
      enrollments = GrdaWarehouse::Hud::Enrollment.where(data_source_id: @data_source.id)
      expect(enrollments.count).to eq(@enrollment_count_after_first_import)
      expect(enrollments.where.not(pending_date_deleted: nil)).to be_empty
    end
  end

  context 'when ingest begins on a re-import' do
    include_context 'with a clean warehouse'

    before(:all) do
      import_hmis_csv_fixture(full_fixture, data_source: @data_source, version: 'AutoMigrate', run_jobs: false, stop_version: '2026')
      @job = build_stopping_job { false }
      @statements = []
      subscriber = ActiveSupport::Notifications.subscribe('sql.active_record') { |*, payload| @statements << payload[:sql] }
      begin
        run_import(subset_fixture, @data_source, @job)
      ensure
        ActiveSupport::Notifications.unsubscribe(subscriber)
      end
    end

    it 'locks the job row, then reads the cancellation flag, then marks the importer log importing' do
      lock = @statements.index { |sql| sql.include?('delayed_jobs') && sql.include?('FOR UPDATE') }
      expect(lock).not_to be_nil
      flag_read = @statements.index.with_index { |sql, i| i > lock && sql.include?('delayed_jobs') && sql.include?('cancellation_requested_at') && sql.start_with?('SELECT') }
      expect(flag_read).not_to be_nil
      status_write = @statements.index.with_index { |sql, i| i > flag_read && sql.start_with?('UPDATE "hmis_csv_importer_logs"') }
      expect(status_write).not_to be_nil
    end
  end

  context 'when the stop is requested after ingest starts' do
    include_context 'with a clean warehouse'

    before(:all) do
      import_hmis_csv_fixture(full_fixture, data_source: @data_source, version: 'AutoMigrate', run_jobs: false, stop_version: '2026')
      @job = build_stopping_job { false }
      StopImportSpecHook.stop_at = :mark_tree_as_dead
      StopImportSpecHook.stop_row_id = @job.provider_job_id
      @error = run_import_capturing_stop(subset_fixture, @data_source, @job)
    end

    it 'runs the import to completion although a stop was requested' do
      expect(Delayed::Job.find(@job.provider_job_id).cancellation_requested_at).to be_within(5.minutes).of(Time.current)
      expect(@error).to be_nil
      expect(import_log_for(@data_source).importer_log.status).to eq('complete')
    end

    it 'applies the removals' do
      expect(GrdaWarehouse::Hud::Enrollment.only_deleted.where(data_source_id: @data_source.id, EnrollmentID: removed_enrollment_id).count).to eq(1)
    end

    it 'reports the stop cutoff as passed while the first run of its import log is still ingesting' do
      expect(StopImportSpecHook.cutoff_seen).to be(true)
    end
  end

  context 'when the stop is requested after the last pre-ingest analyze' do
    include_context 'with a clean warehouse'

    before(:all) do
      @job = build_stopping_job { false }
      StopImportSpecHook.analyze_calls = 0
      StopImportSpecHook.notified = nil
      StopImportSpecHook.stop_at = :last_analyze_tables
      StopImportSpecHook.stop_row_id = @job.provider_job_id
      @error = run_import_capturing_stop(full_fixture, @data_source, @job)
    end

    it 'stops before sending import status notifications' do
      expect(@error).to be_a(ApplicationJob::JobCancelled)
      expect(import_log_for(@data_source).importer_log.status).to eq('cancelled')
      expect(StopImportSpecHook.notified).to be_nil
    end
  end

  context 'when the stop is requested while notifications go out on an import that ingests' do
    include_context 'with a clean warehouse'

    before(:all) do
      @job = build_stopping_job { false }
      StopImportSpecHook.notified = nil
      StopImportSpecHook.stop_at = :notify_of_import_status
      StopImportSpecHook.stop_row_id = @job.provider_job_id
      @error = run_import_capturing_stop(full_fixture, @data_source, @job)
    end

    it 'completes the import, because notifications go out only after the stop cutoff' do
      expect(@error).to be_nil
      expect(StopImportSpecHook.notified).to be(true)
      expect(import_log_for(@data_source).importer_log.status).to eq('complete')
      expect(GrdaWarehouse::Hud::Enrollment.where(data_source_id: @data_source.id)).to exist
    end
  end

  context 'when the stop is requested as a dry run pauses' do
    include_context 'with a clean warehouse'

    before(:all) do
      @job = build_stopping_job { false }
      StopImportSpecHook.notified = nil
      StopImportSpecHook.stop_at = :pause_import
      StopImportSpecHook.stop_row_id = @job.provider_job_id
      @error = begin
        import_hmis_csv_fixture(full_fixture, data_source: @data_source, version: 'AutoMigrate', run_jobs: false, stop_version: '2026', dry_run: true, active_job: @job)
        nil
      rescue ApplicationJob::JobCancelled => e
        e
      end
    end

    it 'records the import as stopped instead of paused, so it cannot be resumed' do
      import_log = import_log_for(@data_source)
      expect(@error).to be_a(ApplicationJob::JobCancelled)
      expect(import_log.importer_log.status).to eq('cancelled')
      expect(import_log.import_time).to eq('Stopped')
      expect(import_log.resumable?).to be(false)
      expect(StopImportSpecHook.notified).to be_nil
    end
  end

  context 'when a resumed import is stopped' do
    include_context 'with a clean warehouse'

    before(:all) do
      import_hmis_csv_fixture(full_fixture, data_source: @data_source, version: 'AutoMigrate', run_jobs: false, stop_version: '2026', dry_run: true)
      @import = import_log_for(@data_source)
      @import.update_column(:completed_at, 1.hour.ago)
      @paused_completed_at = @import.reload.completed_at
      @import.importer_log.update!(status: 'resuming')

      resume_class = Class.new(Importing::HudZip::ResumeHmisImportJob) { self.queue_adapter = :delayed_job }
      @job = resume_class.new(import_id: @import.id)
      @job.provider_job_id = Delayed::Job.create!(handler: '--- {}').id
      StopImportSpecHook.stop_at = :importing_cutoff
      StopImportSpecHook.stop_row_id = @job.provider_job_id
      @job.perform_now
    end

    it 'records the resumed importer log as cancelled and the import as finished' do
      @import.reload
      expect(@import.importer_log.status).to eq('cancelled')
      expect(@import.completed_at).to be > @paused_completed_at
      expect(GrdaWarehouse::Hud::Enrollment.where(data_source_id: @data_source.id).count).to eq(0)
    end

    it 'shows the import as Stopped and does not offer to resume it' do
      @import.reload
      expect(@import.import_time).to eq('Stopped')
      expect(@import.upload.import_time).to eq('Stopped')
      expect(@import.resumable?).to be(false)
    end
  end
end
