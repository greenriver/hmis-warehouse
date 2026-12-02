###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

module GrdaWarehouse::Tasks::ServiceHistory
  # Queues service history rebuilds for destination clients with no WarehouseClientsProcessed row
  # (see Client#invalidate_service_history): a job for every source enrollment of those clients,
  # each deciding for itself whether to rebuild. After queuing, recreates the clients'
  # WarehouseClientsProcessed rows.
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
