###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

module CePerformance::WarehouseReports
  class ReportsController < ApplicationController
    include WarehouseReportAuthorization
    include AjaxModalRails::Controller
    include ArelHelper
    include BaseFilters
    helper StructuredDataHelper

    before_action :require_can_access_some_version_of_clients!, only: [:details, :clients]
    before_action :set_report, only: [:show, :destroy, :details, :clients, :reload_from_csv]
    # before_action :set_pdf_export, only: [:show]

    def index
      @pagy, @reports = pagy(report_scope.ordered)
      @report = report_class.new(user_id: current_user.id)
      @filter.default_project_type_codes = @report.default_project_type_codes
      previous_report = report_scope.where(user_id: current_user.id).last
      @filter.update(previous_report.options) if previous_report

      # Make sure the form will work
      filters
    end

    def show
      @results = @report.results.to_a
      respond_to do |format|
        format.html {}
        format.xlsx do
          filename = "#{@report.title&.tr(' ', '-')}-#{Date.current.strftime('%Y-%m-%d')}.xlsx"
          headers['Content-Disposition'] = "attachment; filename=#{filename}"
        end
      end
    end

    def create
      @report = report_class.new(
        user_id: current_user.id,
      )
      @report.filter = @filter

      if @filter.valid?
        @report.save
        ::WarehouseReports::GenericReportJob.perform_later(
          user_id: current_user.id,
          report_class: @report.class.name,
          report_id: @report.id,
        )
        # Make sure the form will work
        filters
        respond_with(@report, location: ce_performance_warehouse_reports_reports_path)
      else
        @pagy, @reports = pagy(report_scope.ordered)
        filters
        render :index
      end
    end

    def destroy
      @report.destroy
      respond_with(@report, location: ce_performance_warehouse_reports_reports_path)
    end

    def details
      @key = @report.results_for_display[details_params[:category_name]][:reporting].keys.detect do |k|
        details_params[:key] == k.to_s
      end
      @category_name = @report.results_for_display.keys.detect { |m| m == details_params[:category_name] }
      @result = @report.results_for_display[@category_name][:reporting][@key]
      @comparison = @report.results_for_display[@category_name][:comparison][@key]
    end

    def clients
      @key = @report.results_for_display[details_params[:category_name]][:reporting].keys.detect do |k|
        details_params[:key] == k.to_s
      end
      @category_name = @report.results_for_display.keys.detect { |m| m == details_params[:category_name] }
      @period = (@report.available_periods.detect { |p| p.to_s == params[:period] } || :reporting).to_sym
      @result = @report.results_for_display[@category_name][@period][@key]
      @sub_population = CePerformance::Client.subpopulations(@report).values.map(&:to_s).detect { |sp| params[:sub_population] == sp }&.to_sym # Note, blank will not apply sub-population limits
      @sub_population_title = CePerformance::Client.subpopulations(@report).invert[@sub_population]
      @vispdat_range = @report.vispdat_ranges.detect { |m| m == params[:vispdat_range] }
      @vispdat_type = @report.vispdat_types.detect { |m| m == params[:vispdat_type] }
      @event_type = @result.class.available_event_ids.detect { |m| m == params[:event_type]&.to_i }
      @exit_type = @result.class.available_exit_destination_ids.detect { |m| m == params[:exit_type]&.to_i }
      @clients = @result.clients_for(report: @report, period: @period, sub_population: @sub_population, vispdat_range: @vispdat_range, event_type: @event_type, vispdat_type: @vispdat_type, exit_type: @exit_type)
      current_user.policy_context.preload_client_dependencies(@clients.map(&:destination_client_id))
      respond_to do |format|
        format.html {}
        format.xlsx do
          filename = "#{"#{@result.class.title} #{@report.clients_title(sub_population_title: @sub_population_title, vispdat_range: @vispdat_range, vispdat_type: @vispdat_type)}".tr(' ', '-')}-#{Date.current.to_fs(:db)}.xlsx"
          headers['Content-Disposition'] = "attachment; filename=#{filename}"
        end
      end
    end

    def details_params
      params.permit(:key, :category_name)
    end
    helper_method :details_params

    private def set_report
      @report = report_scope.find(params[:id].to_i)
    end

    private def report_scope
      report_class.visible_to(current_user)
    end

    private def report_class
      CePerformance::Report
    end

    def filter_params
      site_coc_codes = GrdaWarehouse::Config.get(:site_coc_codes).presence&.split(/,\s*/)
      default_options = {
        sub_population: :clients,
        coc_codes: site_coc_codes,
        comparison_pattern: :prior_year,
      }
      return { filters: default_options } unless params[:filters].present?

      filters = params.permit(filters: @filter.known_params)
      filters[:filters][:coc_codes] ||= site_coc_codes
      # Enforce comparison
      filters[:filters][:comparison_pattern] = :prior_year
      filters
    end
    helper_method :filter_params

    private def set_pdf_export
      @pdf_export = CePerformance::DocumentExports::ReportExport.new
    end

    private def filter_class
      ::Filters::HudFilterBase
    end

    private def flash_interpolation_options
      { resource_name: @report.title }
    end

    def formatted_cell(cell)
      return view_context.structured_data_table(cell) if cell.is_a?(Array) || cell.is_a?(Hash)
      return view_context.yes_no(cell) if cell.in?([true, false])

      cell
    end
    helper_method :formatted_cell
  end
end
