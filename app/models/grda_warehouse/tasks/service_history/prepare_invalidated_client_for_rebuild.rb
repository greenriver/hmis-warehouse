###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

# Prepares an invalidated destination client for a service history rebuild without first removing
# the rows the rebuild will replace. Each enrollment's rebuild swaps its entry and exit rows in one
# transaction, so those stay readable throughout; its day rows are missing briefly between that
# commit and their re-import. Rows no rebuild will replace (enrollments outside
# Enrollment.rebuildable) are deleted here, so once every rebuild succeeds the result matches a full
# delete-and-rebuild (Client#force_full_service_history_rebuild). An enrollment whose rebuild fails
# before that transaction commits keeps its old rows; a full delete-and-rebuild would leave none.
#
# Does nothing unless the client has been invalidated (Client#invalidate_service_history), and does
# not touch WarehouseClientsProcessed itself.
module GrdaWarehouse::Tasks::ServiceHistory
  class PrepareInvalidatedClientForRebuild
    include ArelHelper

    # Rows each enrollment's rebuild replaces
    ENROLLMENT_RECORD_TYPES = [:entry, :exit].freeze
    # Legacy per-day rows; days now live in service_history_services and no rebuild replaces these
    LEGACY_DAY_RECORD_TYPES = [:service, :extrapolated].freeze

    attr_reader :client

    # @param client [GrdaWarehouse::Hud::Client] a destination client
    def initialize(client)
      @client = client
    end

    def run!
      return unless client.service_history_invalidated?

      # No per-client lock: queue_clients serializes callers under ServiceHistory::Builder::ADVISORY_LOCK_NAME,
      # and running alongside Client#force_full_service_history_rebuild is harmless (both only delete this
      # client's rows and clear processed_as). Sharing that method's lock would make it skip silently.
      # source_enrollments spans data sources, so this can deadlock with an import updating or soft-deleting Enrollment rows
      GrdaWarehouseBase.retry_on_deadlock("prepare invalidated client #{client.id} for rebuild") do
        delete_rows_the_rebuild_will_not_replace
        client.source_enrollments.update_all(processed_as: nil)
      end
    end

    private def delete_rows_the_rebuild_will_not_replace
      client_service_history.where(record_type: LEGACY_DAY_RECORD_TYPES).delete_all

      existing_keys = client_service_history.
        where(record_type: ENROLLMENT_RECORD_TYPES).
        distinct.
        pluck(:data_source_id, :enrollment_group_id, :project_id)
      return if existing_keys.empty?

      orphaned_keys = existing_keys - rebuildable_keys

      orphaned_keys.each do |data_source_id, enrollment_group_id, project_id|
        orphaned_rows = client_service_history.where(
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
      source_enrollment_ids = client.source_enrollments.select(:id)

      GrdaWarehouse::Tasks::ServiceHistory::Enrollment.
        rebuildable.
        where(id: source_enrollment_ids).
        distinct.
        pluck(e_t[:data_source_id], e_t[:EnrollmentID], e_t[:ProjectID])
    end

    private def client_service_history
      GrdaWarehouse::ServiceHistoryEnrollment.where(client_id: client.id)
    end
  end
end
