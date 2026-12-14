###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

module GrdaWarehouse::Tasks::ServiceHistory
  # Rebuilds service history for destination clients with no WarehouseClientsProcessed row (see
  # Client#invalidate_service_history). It selects clients only by that row, not by enrollment
  # state: a stale or unprocessed enrollment on a client that still has its row is left to
  # Enrollment.batch_process_unprocessed! and the nightly date-range pass.
  #
  # queue_clients clears processed_as on the selected clients' source enrollments
  # (PrepareInvalidatedClientForRebuild) and queues them. Each job's service_history_valid? check
  # then fails, so every rebuildable enrollment is rebuilt in full. The WarehouseClientsProcessed
  # rows are recreated right after queuing, without waiting for the jobs.
  class Add < Base
    include TsqlImport
    include ActiveSupport::Benchmarkable

    def run!
      @client_ids = destination_client_scope.without_service_history.pluck(:id)
      if @client_ids.empty?
        Rails.logger.info 'Nothing to do.'
        return
      end
      process
      GrdaWarehouse::WarehouseClientsProcessed.update_cached_counts(client_ids: @client_ids)
    end

    def clients_needing_update_count
      destination_client_scope.without_service_history.count
    end
  end
end
