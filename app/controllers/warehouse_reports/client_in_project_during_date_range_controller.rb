###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

module WarehouseReports
  class ClientInProjectDuringDateRangeController < ApplicationController
    include WarehouseReportAuthorization
    include ArelHelper

    before_action -> { add_kb_page_topics('clients-in-project-report') }

    def index
      @start = (params.try(:[], :project).try(:[], :start) || oct_1).to_date
      @end   = (params.try(:[], :project).try(:[], :end) || nov_30).to_date
      if params[:project].blank?
        @project = project_source.first
        @project_id = @project.id
      else
        @project_id = params[:project][:id].to_i
        @project = project_source.find_by(id: @project_id)
      end
      @enrollments = @project.service_history_enrollments.entry.
        open_between(start_date: @start, end_date: @end).
        joins(:client).
        preload(:client).
        distinct.
        select(:client_id)
      @clients = client_source.where(id: @enrollments).order(:LastName, :FirstName)

      respond_to do |format|
        format.html do
          @pagy, @clients = pagy(@clients)
          current_user.policy_context.preload_client_dependencies(@clients.map(&:id))
        end
        format.xlsx do
          # Instantiates every row. The xlsx view iterates this same relation, so this adds no memory
          # beyond what the view loads and avoids running the query twice.
          current_user.policy_context.preload_client_dependencies(@clients.map(&:id))
        end
      end
    end

    # AHAR reporting dates
    private def oct_1
      @oct_1 ||= begin
        d1 = Date.current
        d2 = "#{d1.year - 1}-10-01".to_date
        d2 -= 1.year while d2 + 1.year - 1.day > d1
        d2
      end
    end

    private def nov_30
      oct_1 + 1.year - 1.day
    end

    private def client_source
      GrdaWarehouse::Hud::Client.destination
    end

    private def project_source
      GrdaWarehouse::Hud::Project.viewable_by(current_user, permission: :can_view_assigned_reports)
    end

    private def service_history_source
      GrdaWarehouse::ServiceHistoryEnrollment
    end
  end
end
