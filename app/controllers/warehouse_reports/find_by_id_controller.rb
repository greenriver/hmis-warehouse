###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

module WarehouseReports
  class FindByIdController < ApplicationController
    include WarehouseReportAuthorization

    MAX_IDS = 1_000

    def index
      @ids = []
      @clients = []
    end

    def search
      @ids = id_params[:id].to_s.strip.split(/\W+/).uniq
      @clients = if @ids.empty?
        []
      elsif @ids.size > MAX_IDS
        flash.now[:alert] = "Search at most #{MAX_IDS} ids at a time."
        []
      else
        client_source.where(id: @ids).
          select(:id, :data_source_id, :FirstName, :LastName, :SSN, :DOB, :VeteranStatus).
          preload(:source_clients).
          to_a
      end
      current_user.policy_context.preload_client_dependencies(@clients.map(&:id))
      respond_to do |format|
        format.html {}
        format.xlsx do
          render xlsx: 'search', filename: 'client_details.xlsx'
        end
      end
    end

    private def id_params
      params.require(:client)
    end
    private def client_source
      GrdaWarehouse::Hud::Client.destination.destination_visible_to(current_user)
    end
  end
end
