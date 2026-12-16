###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

module HmisDataQualityTool::WarehouseReports
  class ReportsController < ApplicationController
    include WarehouseReportAuthorization
    include AjaxModalRails::Controller
    include ArelHelper
    include BaseFilters
    include HistoryFilter
    helper StructuredDataHelper

    before_action :require_can_access_some_version_of_clients!, only: [:details, :items]
    before_action :set_report, only: [:show, :by_client, :by_chart, :destroy, :details, :items]
    before_action :set_pdf_export, only: [:show]
    before_action :set_chart_pdf_export, only: [:by_chart]
    before_action :set_excel_export, only: [:show]
    before_action :set_excel_by_client_export, only: [:by_client]

    def index
      reports = apply_view_filters(report_scope)
      @pagy, @reports = pagy(reports.diet.ordered)
      @report = report_class.new(user_id: current_user.id)
      @filter.default_project_type_codes = @report.default_project_type_codes
      previous_report = report_scope.where(user_id: current_user.id).last
      @filter.update(previous_report.options) if previous_report && params[:filters].blank?

      # Make sure the form will work
      filters
    end

    def show
      respond_to do |format|
        format.html {}
        format.xlsx do
          filename = "#{@report.title&.tr(' ', '-')}-By-Category-#{Date.current.strftime('%Y-%m-%d')}.xlsx"
          headers['Content-Disposition'] = "attachment; filename=#{filename}"
        end
      end
    end

    def by_client
      @clients = @report.clients.preload(client: :data_source).order(:last_name, :first_name)
      @pivot_details = @report.pivot_details
      @pagy, @clients = pagy(@clients)
      current_user.policy_context.preload_client_dependencies(@clients.map(&:destination_client_id_for_pii))
      respond_to do |format|
        format.html {}
        format.xlsx do
          filename = "#{@report.title&.tr(' ', '-')}-By-Client-#{Date.current.strftime('%Y-%m-%d')}.xlsx"
          headers['Content-Disposition'] = "attachment; filename=#{filename}"
        end
      end
    end

    def by_chart
      @per_page_js = [
        'hmis_dq_tool_chart',
        'hmis_dq_tool_completeness',
        'hmis_dq_tool_time_to_enter',
        'hmis_dq_tool_time_in_enrollment',
      ]
    end

    def create
      @report = report_class.new(
        user_id: current_user.id,
        # For compatibility with HudReports::ReportInstance
        report_name: report_class.untranslated_title,
        manual: true,
        question_names: [],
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
        respond_with(@report, location: @report.index_path)
      else
        @pagy, @reports = pagy(report_scope.ordered)
        set_view_filter
        filters
        render :index
      end
    end

    def destroy
      @report.destroy
      respond_with(@report, location: @report.index_path)
    end

    def details
      @key = @report.results_for_display[details_params[:category_name]][:reporting].keys.detect do |k|
        details_params[:key] == k.to_s
      end
      @category_name = @report.results_for_display.keys.detect { |m| m == details_params[:category_name] }
      @result = @report.results_for_display[@category_name][:reporting][@key]
      @comparison = @report.results_for_display[@category_name][:comparison][@key]
    end

    def items
      @key = @report.known_keys.detect do |k|
        details_params[:key] == k.to_s
      end

      @result = @report.result_from_key(@key)
      # items_for creates a cell for any key, so an unknown key skips it
      @items = @key.nil? ? [] : @report.items_for(@key)

      # Preload project dependencies for PII policy checks
      all_project_ids = all_project_ids_from_items(@items)
      current_user.policy_context.preload_project_dependencies(all_project_ids)
      current_user.policy_context.preload_client_dependencies(@items.map(&:destination_client_id_for_pii))
      @overlap_lookup = @report.overlap_details_lookup(items: @items, user: current_user) if overlap_detail_columns?
      @project_names = @report.project_names_for(items: @items, user: current_user)

      respond_to do |format|
        format.html {}
        format.xlsx do
          next head(:not_found) if @result.nil?

          title = "#{@result.category} #{@result.title}"
          filename = "#{sanitized_name(title)}-#{Date.current.to_fs(:db)}.xlsx"
          headers['Content-Type'] = GrdaWarehouse::DocumentExport::EXCEL_MIME_TYPE
          headers['Content-Disposition'] = "attachment; filename=#{filename}"
        end
      end
    end

    def sanitized_name(name)
      # See https://www.keynotesupport.com/excel-basics/worksheet-names-characters-allowed-prohibited.shtml
      name.gsub(/[',\*\/\\\?\[\]\:]/, '-').gsub(' - ', '-').gsub(' ', '-')
    end

    def details_params
      params.permit(:key)
    end
    helper_method :details_params

    # Only drilldowns with a column of overlap details need the lookup
    private def overlap_detail_columns?
      return false unless @result&.slug.present?

      item_class = @result.item_class.constantize
      headers = item_class.detail_headers_for(@result.slug, @report, export: true)
      headers.keys.any? { |k| item_class.structured_value_spec(k).described? }
    end

    private def set_report
      @report = report_scope.find(params[:id].to_i)
    end

    private def set_pdf_export
      @pdf_export = HmisDataQualityTool::DocumentExports::ReportExport.new
    end

    private def set_chart_pdf_export
      @pdf_export = HmisDataQualityTool::DocumentExports::ReportChartPdfExport.new
    end

    private def set_excel_export
      @excel_export = HmisDataQualityTool::DocumentExports::ReportExcelExport.new
    end

    private def set_excel_by_client_export
      @excel_export = HmisDataQualityTool::DocumentExports::ReportByClientExcelExport.new
    end

    private def report_scope
      report_class.visible_to(current_user)
    end

    private def report_class
      HmisDataQualityTool::Report
    end

    private def set_filter
      @filter = filter_class.new(user_id: current_user.id, enforce_one_year_range: false, require_service_during_range: false)
      @filter.update(filter_params[:filters]) if filter_params[:filters].present?
    end

    def filter_params
      site_coc_codes = GrdaWarehouse::Config.default_site_coc_codes
      default_options = {
        sub_population: :clients,
        coc_codes: site_coc_codes,
        comparison_pattern: :prior_year,
      }
      return { filters: default_options } unless params[:filters].present?

      filters = params.permit(filters: @filter.known_params)
      filters[:filters][:coc_codes] ||= site_coc_codes
      filters
    end
    helper_method :filter_params

    private def filter_class
      ::Filters::HudFilterBase
    end

    private def path_for_clear_view_filter
      hmis_data_quality_tool_warehouse_reports_reports_path
    end
    helper_method :path_for_clear_view_filter

    private def flash_interpolation_options
      { resource_name: @report.title }
    end

    def formatted_cell(cell, spec: StructuredData::ColumnSpec::NONE)
      table = view_context.structured_data_cell(cell, spec: spec)
      return table if table
      return view_context.yes_no(cell) if cell.in?([true, false])

      cell
    end
    helper_method :formatted_cell

    # Collects all project_ids from items, handling both Client (with project_ids) and Enrollment (with project_id) types
    def all_project_ids_from_items(items)
      items.flat_map { |item| item.respond_to?(:project_ids) ? item.project_ids : [item.project_id] }.compact.uniq
    end
    helper_method :all_project_ids_from_items
  end
end
