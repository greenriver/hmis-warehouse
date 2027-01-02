###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

module WarehouseReports
  class FirstTimeHomelessController < ApplicationController
    include ArelHelper
    include WarehouseReportAuthorization
    include SubpopulationHistoryScope
    include ClientDetailReports
    include Filter::FilterScopes

    before_action -> { add_kb_page_topics('first-time-homeless-report', 'report-filters') }
    before_action :set_limited, only: [:index]
    before_action :set_filter

    def index
      race_columns = GrdaWarehouse::Hud::Client.race_fields.map { |f| c_t[f] }
      columns = [
        :id,
        :FirstName,
        :LastName,
        she_t[:date],
        :VeteranStatus,
        :DOB,
      ] + race_columns
      @clients = client_source.joins(:first_service_history).
        where(id: first_time_homeless_client_ids).
        preload(
          :first_service_history,
          first_service_history: { project: :organization },
          source_clients: :data_source,
        ).
        select(*columns).
        order(she_t[:date], :LastName, :FirstName)
      @filter.errors.add(:project_type_codes, message: 'are required') if @filter.project_type_codes.blank?

      respond_to do |format|
        format.html do
          @pagy, @clients = pagy(@clients)
          current_user.policy_context.preload_client_dependencies(@clients.map(&:id))
        end
        format.xlsx do
          current_user.policy_context.preload_client_dependencies(@clients.map(&:id))
        end
      end
    end

    def first_time_homeless_client_ids
      @filter.project_type_codes = HudHelper.util.homeless_project_type_codes unless @filter.project_type_ids.present?
      @first_time_homeless_client_ids ||= begin
        ids = []
        # Ensure first project also has services in the correct project type
        @filter.project_type_ids.each do |project_type|
          ids += first_time_homeless_within_range(project_type).distinct.pluck(:client_id)
        end
        ids
      end
    end

    def first_time_homeless_within_range(project_type)
      @project_types = @filter.project_type_ids
      scope = service_history_source.entry.in_project_type(project_type).
        with_service_between(start_date: @filter.start, end_date: @filter.end).
        where(client_id: service_history_source.first_date.
          started_between(start_date: @filter.start, end_date: @filter.end).
          in_project_type(project_type).select(:client_id))

      scope = history_scope(scope, @filter.sub_population)
      scope = filter_for_project_type(scope)
      scope = filter_for_organizations(scope)
      scope = filter_for_projects(scope)
      scope = filter_for_age(scope)
      scope = filter_for_head_of_household(scope)
      scope = filter_for_cocs(scope)
      scope = filter_for_gender(scope)
      scope = filter_for_race(scope)
      scope = scope.joins(:project).merge(GrdaWarehouse::Hud::Project.viewable_by(current_user, permission: :can_view_assigned_reports))
      scope
    end

    def client_source
      GrdaWarehouse::Hud::Client.destination
    end

    # Present a chart of the counts from the previous year
    def summary
      @filter.start = 1.years.ago.to_date
      @filter.end = 1.days.ago.to_date
      @counts = service_history_source.first_date.
        select(:date, :client_id).
        where(client_id: first_time_homeless_client_ids).
        where(date: @filter.range).
        in_project_type(@filter.project_type_ids).
        order(date: :asc).pluck(:date, :client_id).
        group_by { |date, _client_id| date }.
        transform_values(&:count)

      # Explicit ISO keys: the JSON encoder would otherwise use Date#to_s ("Jan 29, 2025"),
      # which the chart's %Y-%m-%d x-axis format doesn't match
      render json: @counts.transform_keys(&:iso8601)
    end
  end
end
