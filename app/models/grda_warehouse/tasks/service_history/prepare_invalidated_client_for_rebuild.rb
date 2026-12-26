###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

# Prepares an invalidated destination client (Client#invalidate_service_history) for the
# enrollment rebuilds that ServiceHistory::Builder.queue_clients queues right after it.
# Client#merge_from also runs it on a merge's previous destination client, so that client's rows
# for the enrollments that moved away are deleted with the merge.
#
# Deletes the client's service history rows that no rebuild will replace: rows for enrollments
# outside Enrollment.rebuildable (deleted, missing project or data source, moved to another
# client). Rows for rebuildable enrollments stay readable until that enrollment's rebuild
# replaces them; if the rebuild fails, the old rows remain.
# Clears processed_as on the client's source enrollments so each rebuild runs in full. An
# enrollment whose rebuild fails keeps processed_as nil, so Enrollment.batch_process_unprocessed!
# picks it up again.
#
# Does nothing for a client that hasn't been invalidated, and doesn't touch
# WarehouseClientsProcessed. Client#force_full_service_history_rebuild is the alternative that
# deletes all of the client's rows up front.
module GrdaWarehouse::Tasks::ServiceHistory
  class PrepareInvalidatedClientForRebuild
    # Rows each enrollment's rebuild replaces
    ENROLLMENT_RECORD_TYPES = [:entry, :exit].freeze

    attr_reader :client

    # @param client [GrdaWarehouse::Hud::Client] a destination client
    def initialize(client)
      @client = client
    end

    def run!
      return unless client.service_history_invalidated?

      # No per-client lock. queue_clients runs this under ServiceHistory::Builder::ADVISORY_LOCK_NAME and
      # Client#merge_from runs it without that lock. Overlapping runs for the same client, or a run alongside
      # Client#force_full_service_history_rebuild, are harmless: each only deletes this client's rows and
      # clears processed_as. Sharing force_full's lock would make it skip silently.
      # source_enrollments spans data sources, so this can deadlock with an import updating or soft-deleting Enrollment rows
      GrdaWarehouseBase.retry_on_deadlock("prepare invalidated client #{client.id} for rebuild") do
        delete_enrollments_the_rebuild_will_not_replace
        client.source_enrollments.update_all(processed_as: nil)
      end
    end

    private def delete_enrollments_the_rebuild_will_not_replace
      existing_keys = client_service_history_enrollments.
        where(record_type: ENROLLMENT_RECORD_TYPES).
        distinct.
        pluck(:data_source_id, :enrollment_group_id, :project_id)
      return if existing_keys.empty?

      orphaned_keys = existing_keys - rebuildable_keys

      orphaned_keys.each do |data_source_id, enrollment_group_id, project_id|
        orphaned_rows = client_service_history_enrollments.where(
          record_type: ENROLLMENT_RECORD_TYPES,
          data_source_id: data_source_id,
          enrollment_group_id: enrollment_group_id,
          project_id: project_id,
        )
        # Day rows are removed by the foreign key cascade
        orphaned_rows.delete_all
      end
    end

    # Same shape as the service_history_enrollments keys: enrollment_group_id holds EnrollmentID and
    # project_id holds ProjectID
    private def rebuildable_keys
      # Plucked, not nested: the combined query exceeds join_collapse_limit, so Postgres joins every
      # client's enrollments before filtering to this client.
      source_enrollment_ids = client.source_enrollments.pluck(:id)

      GrdaWarehouse::Tasks::ServiceHistory::Enrollment.
        rebuildable.
        where(id: source_enrollment_ids).
        distinct.
        pluck(:data_source_id, :EnrollmentID, :ProjectID)
    end

    private def client_service_history_enrollments
      GrdaWarehouse::ServiceHistoryEnrollment.where(client_id: client.id)
    end
  end
end
