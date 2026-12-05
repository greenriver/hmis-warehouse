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
    MAX_ID_DIGITS = 18

    def index
      @ids = []
      @clients = []
    end

    def search
      @ids = id_params[:id].to_s.scan(/\d+/).reject { |digits| digits.sub(/\A0+/, '').length > MAX_ID_DIGITS }.map(&:to_i).uniq
      if @ids.size > MAX_IDS
        flash.now[:alert] = "Search at most #{MAX_IDS} ids at a time."
        @clients = []
        return render(:search, formats: [:html], content_type: 'text/html')
      end

      @clients = if @ids.empty?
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
