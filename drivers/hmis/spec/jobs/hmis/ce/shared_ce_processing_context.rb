###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'

RSpec.shared_context 'with ce processing setup' do
  let!(:destination_data_source) { create :destination_data_source }
  let!(:client1) { create :grda_warehouse_hud_client, data_source: destination_data_source }
  let!(:client2) { create :grda_warehouse_hud_client, data_source: destination_data_source }
  let!(:client3) { create :grda_warehouse_hud_client, data_source: destination_data_source }

  before do
    allow(HmisEnforcement).to receive(:hmis_enabled?).and_return(true)
    allow_any_instance_of(Hmis::Ce::Configuration).to receive(:enabled?).and_return(true)
    # Prevent automatic rebuilding of pools, so unit group stays associated with the pool and pool is considered active.
    # This is acceptable tests that use this shared setup are testing pool processing, not pool building.
    allow_any_instance_of(Hmis::Ce::Match::CandidatePoolBuilder).to receive(:call)
  end

  let!(:ce_data_source) { create(:hmis_primary_data_source) }
  let!(:pool) { create(:hmis_ce_match_candidate_pool_active_with_unit_group, data_source: ce_data_source) }
  let(:now) { Time.current }

  before(:all) { cleanup_test_environment }
end

RSpec.shared_examples 'a self-scheduling job' do |wait_time:|
  context 'with self-scheduling' do
    it 'schedules next batch when wait_time is provided' do
      travel_to now do
        described_class.perform_now(wait_time: wait_time)

        enqueued_job = enqueued_jobs.find { |j| j[:job] == described_class }
        expect(enqueued_job).to be_present
        expect(enqueued_job[:at].to_i).to eq((now + wait_time).to_i)
      end
    end

    it 'does not schedule next batch when wait_time is nil' do
      described_class.perform_now(wait_time: nil)

      enqueued_job = enqueued_jobs.find { |j| j[:job] == described_class }
      expect(enqueued_job).to be_nil
    end
  end
end

# Covers Hmis::Ce::SelfSchedulingJob.ensure_running, the hourly recovery for a chain whose
# worker was killed mid-run. `lock_held_hook` names an instance method called from inside
# `with_lock`, used to check that the probe and the lock use the same name.
RSpec.shared_examples 'a self-scheduling job with hourly recovery' do |wait_time:, lock_held_hook:|
  describe '.ensure_running' do
    let(:dead_worker) { 'delayed_job.0 host:dead-pod-123 pid:9' }
    let(:job_wait_time) { wait_time }

    before do
      Delayed::Job.delete_all
      clear_enqueued_jobs
      # Dirty pool so ProcessPoolsJob.should_enqueue? is true; enqueue decisions then depend
      # only on the existing rows. Harmless for ProcessClientsJob.
      create(:hmis_ce_change_marker, trackable: pool, current_version: 1, processed_version: 0)
      allow(described_class).to receive(:sleep)
    end

    def create_dj_row(locked_at: nil, locked_by: nil, failed_at: nil)
      serialized_job = described_class.new(wait_time: job_wait_time).serialize
      wrapper = ActiveJob::QueueAdapters::DelayedJobAdapter::JobWrapper.new(serialized_job)
      row = Delayed::Job.enqueue(wrapper)
      row.update_columns(locked_at: locked_at, locked_by: locked_by, failed_at: failed_at)
      row
    end

    def lock_columns(row)
      row.reload.slice(:locked_at, :locked_by)
    end

    it 'recovers a dead row' do
      travel_to now do
        row = create_dj_row(locked_at: 10.minutes.ago, locked_by: dead_worker)
        expect(Sentry).to receive(:capture_message).
          with(
            "#{described_class.name}: reclaimed delayed job left locked by a dead worker",
            hash_including(level: :warning, extra: hash_including(delayed_job_id: row.id)),
          )

        expect { described_class.ensure_running(wait_time: wait_time) }.
          not_to have_enqueued_job(described_class)

        expect(lock_columns(row)).to eq('locked_at' => nil, 'locked_by' => nil)
      end
    end

    it 'does not reclaim a healthy long run' do
      travel_to now do
        row = create_dj_row(locked_at: 10.hours.ago, locked_by: dead_worker)
        original_lock = lock_columns(row)
        expect(Sentry).not_to receive(:capture_message)

        GrdaWarehouseBase.with_advisory_lock(described_class.job_lock_name, timeout_seconds: 0) do
          expect { described_class.ensure_running(wait_time: wait_time) }.
            not_to have_enqueued_job(described_class)
        end

        expect(lock_columns(row)).to eq(original_lock)
      end
    end

    it 'does not reclaim inside the grace period' do
      travel_to now do
        row = create_dj_row(locked_at: 1.minute.ago, locked_by: dead_worker)
        original_lock = lock_columns(row)
        expect(Sentry).not_to receive(:capture_message)

        described_class.ensure_running(wait_time: wait_time)

        expect(lock_columns(row)).to eq(original_lock)
      end
    end

    it 'does not reclaim when liveness is unknown' do
      travel_to now do
        row = create_dj_row(locked_at: 10.minutes.ago, locked_by: dead_worker)
        original_lock = lock_columns(row)
        allow(GrdaWarehouseBase.connection).to receive(:advisory_lock_exists_for?).and_return(nil)
        expect(Sentry).not_to receive(:capture_message)

        described_class.ensure_running(wait_time: wait_time)

        expect(lock_columns(row)).to eq(original_lock)
      end
    end

    it 'does not reclaim a finishing row deleted during the recheck wait' do
      travel_to now do
        row = create_dj_row(locked_at: 10.minutes.ago, locked_by: dead_worker)
        allow(described_class).to receive(:sleep) { Delayed::Job.where(id: row.id).delete_all }
        expect(Sentry).not_to receive(:capture_message)

        expect(described_class.reclaim_if_dead(row)).to be(false)
      end
    end

    it 'does not reclaim when the lock is taken during the recheck wait' do
      travel_to now do
        row = create_dj_row(locked_at: 10.minutes.ago, locked_by: dead_worker)
        original_lock = lock_columns(row)
        allow(described_class).to receive(:sleep) do
          allow(GrdaWarehouseBase.connection).to receive(:advisory_lock_exists_for?).and_return(true)
        end
        expect(Sentry).not_to receive(:capture_message)

        expect(described_class.reclaim_if_dead(row)).to be(false)
        expect(lock_columns(row)).to eq(original_lock)
      end
    end

    it 'does not reclaim a row re-locked after it was read (compare-and-swap)' do
      travel_to now do
        row = create_dj_row(locked_at: 10.minutes.ago, locked_by: dead_worker)
        stale_row = Delayed::Job.find(row.id)
        row.update_columns(locked_by: 'other worker', locked_at: Time.current)
        expect(Sentry).not_to receive(:capture_message)

        expect(described_class.reclaim_if_dead(stale_row)).to be(false)
        expect(row.reload.locked_by).to eq('other worker')
      end
    end

    it 'does not enqueue when an unlocked pending row exists' do
      create_dj_row

      expect { described_class.ensure_running(wait_time: wait_time) }.
        not_to have_enqueued_job(described_class)
    end

    it 'ignores failed rows' do
      travel_to now do
        failed_row = create_dj_row(
          locked_at: 10.minutes.ago,
          locked_by: dead_worker,
          failed_at: 1.minute.ago,
        )
        original_columns = failed_row.reload.slice(:locked_at, :locked_by, :failed_at)
        expect(Sentry).not_to receive(:capture_message)

        expect { described_class.ensure_running(wait_time: wait_time) }.
          to have_enqueued_job(described_class).with(wait_time: wait_time)

        current_columns = failed_row.reload.slice(:locked_at, :locked_by, :failed_at)
        expect(current_columns).to eq(original_columns)
      end
    end

    it 'never acquires an advisory lock while probing' do
      travel_to now do
        create_dj_row(locked_at: 10.minutes.ago, locked_by: dead_worker)
        allow(Sentry).to receive(:capture_message)
        expect(GrdaWarehouseBase.connection).not_to receive(:try_advisory_lock)

        described_class.ensure_running(wait_time: wait_time)
      end
    end
  end

  it 'probes the same lock name that with_lock holds' do
    lock_held_during_run = nil
    allow_any_instance_of(described_class).to receive(lock_held_hook) do
      lock_held_during_run = GrdaWarehouseBase.connection.advisory_lock_exists_for?(described_class.job_lock_name)
    end

    described_class.perform_now

    expect(lock_held_during_run).to be(true)
  end
end
