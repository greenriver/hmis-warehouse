###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

module WarehouseReports
  class ChronicController < ApplicationController
    include ArelHelper
    include Chronic
    include WarehouseReportAuthorization
    include WarehouseReports::QueuedReportJobs

    before_action -> { add_kb_page_topics('potentially-chronic-report') }
    before_action :load_filter
    before_action :set_sort, except: [:index, :show, :running]

    def index
      if params[:commit].present?
        # Comment to prevent rubocop trailing if
        WarehouseReports::RunChronicJob.perform_later(filter_params.merge(current_user_id: current_user.id))
      end
      @job_reports = queued_reports('RunChronicJob')
      @reports = report_scope.ordered.
        select(report_source.column_names - ['data']).
        limit(50)
      @visible_client_counts = report_source.visible_client_counts(@reports, current_user)
      # Set default filter to prior run
      previous_report = @reports.last
      return unless filter_params.blank? && previous_report

      options = previous_report.parameters['filter'].with_indifferent_access
      @filter = @filter.class.new(options)
    end

    def destroy
      @report = report_scope.find(params[:id].to_i)
      @report.destroy
      respond_with(@report, location: warehouse_reports_chronic_index_path)
    end

    def show
      @report = report_scope.find(params[:id].to_i)
      @clients = @report.clients_visible_to(current_user)
      @sort_options = sort_options

      sort_clients if @clients&.any?
      current_user.policy_context.preload_client_dependencies(Array(@clients).map { |client| client['id'] })

      respond_to do |format|
        format.html
        format.xlsx do
          filter = @report.parameters['filter']
          date = filter ? filter['on'] : ''
          headers['Content-Disposition'] = "attachment; filename=Potentially Chronic Clients on #{date.to_date.strftime('%Y-%m-%d')}.xlsx"
        end
      end
    end

    def running
      @job_reports = queued_reports('RunChronicJob')
      @reports = report_scope.ordered.
        select(report_source.column_names - ['data']).
        limit(50)
      @visible_client_counts = report_source.visible_client_counts(@reports, current_user)
    end

    # Present a chart of the counts from the previous three years
    def summary
      @range = ::Filters::DateRange.new(start: 3.years.ago, end: 1.day.ago)
      ct = chronic_source.arel_table
      @counts = chronic_source.
        where(date: @range.range).
        where(ct[:days_in_last_three_years].gteq(@filter.min_days_homeless.presence || 0))
      @counts = @counts.where(individual: true) if @filter.individual
      @counts = @counts.where(dmh: true) if @filter.dmh
      @counts = @counts.joins(:client).where(Client: { VeteranStatus: 1 }) if @filter.veteran
      @counts = @counts.group(:date).
        order(date: :asc).
        count
      # Explicit ISO keys: the JSON encoder would otherwise use Date#to_s ("Jan 29, 2025"),
      # which the chart's %Y-%m-%d x-axis format doesn't match
      render json: @counts.transform_keys(&:iso8601)
    end

    def report_source
      GrdaWarehouse::WarehouseReports::ChronicReport
    end

    def client_source
      GrdaWarehouse::Hud::Client.destination
    end

    private

    def report_scope
      report_source.visible_to(current_user)
    end

    def sort_clients
      @column, @direction = params.slice(:column, :direction).values
      if @column.nil? || @direction.nil?
        @column = 'chronic.homeless_since'
        @direction = 'desc'
      end
      chronic_sort = @column.split('.')
      @clients = @clients.sort_by do |client|
        if chronic_sort.size == 2
          client['chronic'][chronic_sort.last] || ''
        else
          client[@column]
        end
      end
      @clients.reverse! if @direction == 'desc'
    end

    def sort_options
      [
        { title: 'Last name A-Z', column: 'LastName', direction: 'asc' },
        { title: 'Last name Z-A', column: 'LastName', direction: 'desc' },
        { title: 'First name A-Z', column: 'FirstName', direction: 'asc' },
        { title: 'First name Z-A', column: 'FirstName', direction: 'desc' },
        { title: 'Age (asc)', column: 'age', direction: 'asc' },
        { title: 'Age (desc)', column: 'age', direction: 'desc' },
        { title: 'Homeless since (asc)', column: 'chronic.homeless_since', direction: 'asc' },
        { title: 'Homeless since (desc)', column: 'chronic.homeless_since', direction: 'desc' },
        { title: 'Days in 3 yrs (asc)', column: 'chronic.days_in_last_three_years', direction: 'asc' },
        { title: 'Days in 3 yrs (desc)', column: 'chronic.days_in_last_three_years', direction: 'desc' },
        { title: 'Months in 3 yrs (asc)', column: 'chronic.months_in_last_three_years', direction: 'asc' },
        { title: 'Months in 3 yrs (desc)', column: 'chronic.months_in_last_three_years', direction: 'desc' },
      ]
    end

    def flash_interpolation_options
      { resource_name: 'Potentially Chronic Report' }
    end
  end
end
