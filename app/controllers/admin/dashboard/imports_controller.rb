###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

module Admin::Dashboard
  class ImportsController < ApplicationController
    before_action :require_can_view_imports!
    def index
      sti_col = GrdaWarehouse::ImportLog.inheritance_column
      GrdaWarehouse::ImportLog.inheritance_column = :_disabled
      data_sources = data_source_scope.to_a
      latest_import_ids = GrdaWarehouse::ImportLog.where(data_source_id: data_sources.map(&:id)).
        group(:data_source_id).
        maximum(:id)
      imports_by_data_source = GrdaWarehouse::ImportLog.where(id: latest_import_ids.values).
        diet.
        preload(:data_source, :loader_log, :importer_log).
        index_by(&:data_source_id)
      @imports = data_sources.map do |d|
        imports_by_data_source[d.id] || GrdaWarehouse::ImportLog.new(data_source: d)
      end

      @duplicates = GrdaWarehouse::IdentifyDuplicatesLog.last
      @service_history = GrdaWarehouse::GenerateServiceHistoryLog.last
      source_clients = client_scope.pluck(:id)
      matched_sources = warehouse_client_source.pluck(:source_id)

      @source_clients_with_no_destination = (source_clients - matched_sources).size
    ensure
      GrdaWarehouse::ImportLog.inheritance_column = sti_col
    end

    private def client_scope
      client_source.source
    end

    private def client_source
      GrdaWarehouse::Hud::Client
    end

    private def warehouse_client_source
      GrdaWarehouse::WarehouseClient
    end

    private def data_source_scope
      GrdaWarehouse::DataSource.importable.viewable_by(current_user)
    end
  end
end
