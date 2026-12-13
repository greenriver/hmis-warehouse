###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

# Used to enqueue tasks that should be run once.
# The pattern is something like:
#
# Initializer - inject class into a list
# iterate over the list in the cron job
# If there is a record for that class in the table with no queued_at, then queue a job (and mark it queued)
# To re-run a task, insert a new row with a blank queued_at value
class TaskQueue < ApplicationRecord
  scope :active, -> do
    where(active: true)
  end

  scope :queued, -> do
    where(queued_at: nil)
  end

  # helper to synchronize metadata around the task queue between async workers
  def self.with_task_lock!(task_key, timeout_seconds: 10, &block)
    with_advisory_lock!("#{name}:#{task_key}", timeout_seconds: timeout_seconds, &block)
  end

  def with_task_lock!(&block)
    self.class.with_task_lock!(task_key, &block)
  end

  private def stalled?
    created_at < 3.days.ago && !completed_at
  end

  # enqueue jobs, using TaskQueue for messaging and synchronization.
  # Runs from rake `grda_warehouse:hourly`
  # The expectation is that if the task is in available_tasks, then it should be in the queue
  def self.queue_unprocessed!
    task_keys = available_tasks.keys.map(&:to_s)

    task_keys.each do |task_key|
      with_task_lock!(task_key) do
        # task_key is not unique; a key gets a new row each time the task is re-run.
        task = active.where(task_key: task_key).order(:id).last
        next if task&.queued_at

        task ||= TaskQueue.new(task_key: task_key)
        task.update!(queued_at: Time.current)
        task.delay(queue: ENV.fetch('DJ_LONG_QUEUE_NAME', :long_running)).run!
      end
    end
  end

  def self.available_tasks
    Rails.application.config.queued_tasks
  end

  def run!
    to_run = self.class.available_tasks[task_key.to_sym]
    if to_run.blank?
      handle_unknown_task_key!
      return
    end

    # A failure in to_run bubbles to Delayed Job, which owns retrying and reporting it.
    update!(started_at: Time.current)
    to_run.call
    update!(completed_at: Time.current)
  end

  # A worker running older code can pick up a job whose key it doesn't have registered. This job has
  # to re-queue itself for a potential future worker on fresh code that can handle the task key
  private def handle_unknown_task_key!
    Rails.logger.warn("TaskQueue: unknown task key #{task_key} (TaskQueue id: #{id})")

    if stalled?
      # if no worker found the job definition for stale task record, it's likely not going to. Mark
      # the record inactive so `queue_unprocessed!` starts a fresh row if the key ever comes back,
      # and notify sentry. The job will complete and not retry.
      with_task_lock! { update!(active: false) }
      Sentry.capture_message(
        "TaskQueue: task \"#{task_key}\" abandoned, key is not registered",
        level: :warning,
        extra: { task_id: id },
      )
      return
    end

    # signal to `queue_unprocessed!` that a new job should be enqueued
    with_task_lock! { update!(queued_at: nil) }
  end

  # Register all one-time tasks that should be queued
  def self.register_tasks(config)
    # Fix for chronic calculator
    # Previously, imported data where the enrollment was in a literally homeless project
    # where the client would accumulate days between entry & exit that counted toward
    # "Chronically Homeless at start", the current date was used to make the chronic
    # determination instead of the exit date
    config.queued_tasks[:ch_enrollment_exited_rebuild] = -> do
      # Invalidate the calculation for any enrollment with an exit date
      # that was previously marked chronic at entry
      GrdaWarehouse::ChEnrollment.
        joins(enrollment: :exit).
        where(chronically_homeless_at_entry: true).
        update_all(processed_as: nil)
      GrdaWarehouse::ChEnrollment.maintain!
    end

    # Force a one time rebuild of destination clients to incorporate changes to ClientCleanup
    config.queued_tasks[:client_cleanup_veteran_details] = -> do
      GrdaWarehouse::Hud::Client.destination.pluck_in_batches(
        :id,
        batch_size: 10_000,
      ) do |batch|
        GrdaWarehouse::Tasks::ClientCleanup.new(destination_ids: batch).run!
      end
    end

    # Migrate from collections.coc_codes JSON column to using GrdaWarehouse::Lookups::CocCode
    config.queued_tasks[:migrate_collection_coc_codes] = -> do
      ::Collection.migrate_from_local_coc_codes
    end

    # Initial setup of HUD item lists
    config.queued_tasks[:initialize_hud_list_items_table] = -> do
      GrdaWarehouse::HudListItem.maintain!
    end

    # Migrate existing user notification preferences to alert subscriptions
    config.queued_tasks[:migrate_user_notification_preferences] = -> do
      GrdaWarehouse::AlertDefinition.maintain!
      GrdaWarehouse::ContactAlertSubscription.migrate_user_notification_preferences!
    end

    # FIX for service history services change
    config.queued_tasks[:service_history_services_materialized_rebuild_and_process] = -> do
      GrdaWarehouse::ServiceHistoryServiceMaterialized.rebuild!
      GrdaWarehouse::WarehouseClientsProcessed.update_cached_counts
    end

    # Green River staff account report for tech-ops (Slack notification)
    config.queued_tasks[:gr_staff_report_q1_2026] = -> do
      GrdaWarehouse::Tasks::GrStaffReport.run!
    end

    # Repair Cohort#column_state rows poisoned by a leaked GrdaWarehouse::Cohorts::CohortColumn instance
    config.queued_tasks[:repair_cohort_column_state] = -> do
      GrdaWarehouse::Cohorts::RepairColumnState.run!
    end

    # Backfill ActivityLog#reporting_path for rows that predate it (see
    # db/migrate/20260827150000_add_reporting_path_to_activity_logs.rb)
    config.queued_tasks[:backfill_activity_log_reporting_path] = -> do
      ActivityLog.backfill_reporting_path!
    end

    # Backfill ActivityLog#client_id for rows that predate it, then build the index the client
    # audit page queries; the index goes second so the backfill doesn't maintain it row by row
    config.queued_tasks[:activity_log_client_id] = -> do
      ActivityLog.backfill_client_id!
      ActivityLog.ensure_client_id_index!
    end

    # Index behind the User Access Summary report's HMIS access query
    config.queued_tasks[:hmis_activity_log_user_summary_index] = -> do
      Hmis::ActivityLog.ensure_user_summary_index!
    end

    # Replace the single-column importer_log_id and DateUpdated indexes on each FY2026
    # importer/staging table with one composite index, so set_effective_export_end_date's
    # per-table MAX(DateUpdated) WHERE importer_log_id = ? query stops degrading as these
    # tables accumulate rows across many retained imports. Run as a single task so the
    # CREATE INDEX CONCURRENTLY builds happen one table at a time instead of all at once.
    config.queued_tasks[:hmis_csv_2026_importer_log_id_date_updated_index] = -> do
      HmisCsvTwentyTwentySix.base_importable_files_map.except('Export.csv').each_value do |name|
        HmisCsvTwentyTwentySix.data_lake_file_class(name, 'Importer').ensure_importer_log_id_date_updated_index!
      end
    end

    # Indexes behind client file lists/counts and the HMIS enrollment HouseholdID search; both
    # tables are too busy to index inside a deploy. Remove with the class once rolled out.
    config.queued_tasks[:files_client_id_and_enrollment_household_id_indexes] = -> do
      GrdaWarehouse::Tasks::BuildFilesAndEnrollmentIndexes.run!
    end

    # Index behind the HUD report head of household lookup. A separate key so databases that already
    # ran the task above build it too. Remove with the class once rolled out.
    config.queued_tasks[:service_history_enrollment_household_index] = -> do
      GrdaWarehouse::Tasks::BuildFilesAndEnrollmentIndexes.run!
    end

    # Drops the pending_date_deleted indexes the importer no longer reads, plus a duplicate
    # Enrollment ExportID index. Remove with the class once rolled out.
    config.queued_tasks[:drop_importer_pending_deletion_indexes] = -> do
      GrdaWarehouse::Tasks::DropImporterPendingDeletionIndexes.run!
    end

    # Backfill ClientSplitHistory#split_by_user_id for splits that predate it (see
    # db/warehouse/migrate/20261210120000_add_split_by_user_id_to_client_split_histories.rb).
    # Runs after the deploy, so it also fills splits made on old pods mid-deploy.
    # Remove with the class once rolled out.
    config.queued_tasks[:backfill_client_split_history_split_by_user] = -> do
      GrdaWarehouse::Tasks::BackfillClientSplitHistorySplitByUser.new.run!
    end
  end
end
