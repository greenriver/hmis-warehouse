###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

class ApplicationJob < ActiveJob::Base
  # Custom error to signal that a job should be stopped and discarded or retried
  class JobCancelled < StandardError; end
  class JobInterrupted < StandardError; end

  # discard_on is a standard Active Job feature
  # When JobCancelled is raised, Active Job catches it and prevents any retries.
  discard_on JobCancelled

  # Repeated interruptions of the same job are reported so retry loops stay visible.
  INTERRUPTION_ALERT_THRESHOLD = 3

  rescue_from JobInterrupted do |error|
    # A job run inline with perform_now has no queue row of its own. Let the job that owns the worker requeue itself,
    # rather than requeueing the inner job and letting the outer one carry on.
    raise error if provider_job_id.blank?

    Rails.logger.warn("#{self.class.name} interrupted (execution #{executions}): #{error.message}")
    if executions >= INTERRUPTION_ALERT_THRESHOLD
      Sentry.capture_message(
        "#{self.class.name} interrupted #{executions} times",
        level: :warning,
        extra: { job_id: job_id, provider_job_id: provider_job_id },
      )
    end

    # Re-enqueue on SIGTERM so work resumes after the worker shuts down.
    # Delay to avoid immediately re-running in the same worker loop.
    wait_time = ENV.fetch('RETRY_DELAY_ON_INTERRUPTION', 60).to_i
    retry_job wait: wait_time.seconds
  end

  # By default, jobs are not interruptible once they have started.
  # Subclasses can override this if they have implemented manual cancellation checkpoints.
  def self.interruptible?
    false
  end

  # Check for cancellation before the job starts performing.
  before_perform :check_halt_status!

  def check_halt_status!
    return unless self.class.queue_adapter_name == 'delayed_job'

    # Check for SIGTERM first. A job run inline stops only when the queued job running it
    # is interruptible; otherwise it would stop a job that has already started.
    if SignalHandlerPlugin.current_worker_stopping? && (provider_job_id.present? || SignalHandlerPlugin.current_job_interruptible?)
      msg = 'Job interrupted by SIGTERM'
      Rails.logger.warn(msg)
      raise JobInterrupted, msg
    end

    check_cancellation!
  end

  # Mid-run checkpoint for manual cancellation. Ignores a stopping worker.
  def check_cancellation!
    return unless self.class.queue_adapter_name == 'delayed_job'
    return unless provider_job_id.present?

    requested_at = nil
    Delayed::Job.uncached do
      requested_at = Delayed::Job.where(id: provider_job_id).pluck(:cancellation_requested_at).first
    end
    return unless requested_at

    msg = "Job #{provider_job_id} cancelled"
    Rails.logger.warn(msg)
    raise JobCancelled, msg
  end
end
