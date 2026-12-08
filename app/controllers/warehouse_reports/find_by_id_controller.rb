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
      @ids = parsed_ids
      if @ids.size > MAX_IDS
        flash.now[:alert] = "Search at most #{MAX_IDS} ids at a time."
        @clients = []
        return render(:search, formats: [:html], content_type: 'text/html')
      end

      source_client_ids = @ids.empty? ? [] : GrdaWarehouse::WarehouseClient.where(destination_id: @ids).pluck(:source_id)
      @clients = if source_client_ids.empty?
        []
      else
        client_source(source_client_ids).where(id: @ids).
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

    private def parsed_ids
      digit_runs = id_params[:id].to_s.scan(/\d+/)
      in_range = digit_runs.reject { |digits| digits.sub(/\A0+/, '').length > MAX_ID_DIGITS }
      in_range.map(&:to_i).uniq
    end

    private def client_source(source_client_ids)
      GrdaWarehouse::Hud::Client.destination.destination_visible_to(current_user, source_client_ids: source_client_ids)
    end
  end
end
