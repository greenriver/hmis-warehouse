###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

#
# Hmis::Ce::SelfSchedulingJob
#
# Shared behavior for CE jobs that reschedule themselves as the last step of each run
# (ProcessClientsJob, ProcessPoolsJob). A worker killed mid-run never reschedules, and its
# delayed_jobs row stays locked until Delayed::Worker.max_run_time. `ensure_running`, called
# by the hourly safety net, reclaims such a dead row so the chain resumes, and enqueues a new
# job when none is pending.
#
# A row is dead when it is locked, the lock is older than GRACE_PERIOD, and nobody holds the
# job's class advisory lock. Postgres releases session advisory locks when the connection
# dies, so a healthy run of any length holds the lock and is never considered dead.
#
# Known limitation: if a live run's DB session is dropped (e.g. an RDS reboot), Rails silently
# reconnects and re-runs retryable queries, so the run carries on without the lock. After
# GRACE_PERIOD the hourly probe can reclaim its row, and the two runs each schedule a next
# batch, leaving a duplicate chain. This is rare and accepted: the extra run only repeats work,
# and the duplicate chain ends the first time two runs overlap, because `with_lock` does not
# wait and the run that fails to take the lock exits without rescheduling.
#
# See docs/features/hmis/ce-processing.md
#
module Hmis::Ce::SelfSchedulingJob
  extend ActiveSupport::Concern

  # Covers the gap between delayed_job locking the row and `perform` taking the advisory lock
  GRACE_PERIOD = 5.minutes
  # `with_lock` releases the advisory lock a few ms before delayed_job deletes the row
  # of a finishing run. Wait this long and re-probe before reclaiming.
  RECHECK_DELAY = 2.seconds

  class_methods do
    # Single source of truth for the job-level advisory lock name, used by both
    # `with_lock` and the liveness probe so the two can't drift apart.
    def job_lock_name = name

    # Called by the hourly safety net. Reclaims dead rows in place, and enqueues a new job
    # only when no pending (non-failed) row exists.
    #
    # @param args [Hash] Arguments to pass to perform_later
    def ensure_running(...)
      pending_rows = Delayed::Job.
        jobs_for_class(name).
        where(failed_at: nil).
        to_a
      pending_rows.each { |row| reclaim_if_dead(row) }

      return if pending_rows.any?
      return unless should_enqueue?

      perform_later(...)
    end

    # Clears the lock on a dead row so a worker picks it up again with its original arguments.
    # Public so specs can pass a stale in-memory row to exercise the compare-and-swap.
    #
    # @param row [Delayed::Job]
    # @return [Boolean] true if the row was reclaimed
    def reclaim_if_dead(row)
      return false if row.locked_at.nil?
      return false if row.locked_at >= GRACE_PERIOD.ago

      return false unless job_lock_free?

      # End-of-run window: with_lock releases the advisory lock a few ms before
      # delayed_job deletes the row. Wait, then re-probe; a finishing row will
      # have been deleted by then and the compare-and-swap below matches 0 rows.
      sleep(RECHECK_DELAY)
      return false unless job_lock_free?

      # Compare-and-swap: only clear the lock if nobody re-locked, finished, or failed the row
      unchanged_row = Delayed::Job.where(
        id: row.id,
        failed_at: nil,
        locked_by: row.locked_by,
        locked_at: row.locked_at,
      )
      reclaimed_count = unchanged_row.update_all(locked_at: nil, locked_by: nil)
      return false if reclaimed_count.zero?

      report_reclaim(row)
      true
    end

    # Whether the safety net should enqueue a new job when none is pending
    def should_enqueue? = true

    private

    # True only when pg_locks says nobody holds the job lock. Never acquires the lock.
    # A nil result (probe failed, liveness unknown) counts as held.
    def job_lock_free?
      lock_held = GrdaWarehouseBase.with_connection do |conn|
        conn.advisory_lock_exists_for?(job_lock_name)
      end
      lock_held == false
    end

    def report_reclaim(row)
      # Keep the row id out of the message so Sentry groups every reclaim of this job into one issue
      message = "#{name}: reclaimed delayed job left locked by a dead worker"
      Rails.logger.warn("[#{name}] #{message} (id: #{row.id}, locked_by: #{row.locked_by}, locked_at: #{row.locked_at})")
      Sentry.capture_message(
        message,
        level: :warning,
        extra: {
          job_class: name,
          delayed_job_id: row.id,
          locked_by: row.locked_by,
          locked_at: row.locked_at,
        },
      )
    end
  end

  protected

  # Ensures only one instance of the job runs at a time. `timeout_seconds: 0` is deliberate:
  # an overlapping duplicate exits without rescheduling, which collapses duplicate chains.
  def with_lock(&block)
    ::GrdaWarehouseBase.with_advisory_lock(
      self.class.job_lock_name,
      timeout_seconds: 0,
      &block
    )
  end
end
