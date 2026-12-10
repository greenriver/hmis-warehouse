###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

module PerformanceMeasurement::WarehouseReports
  class ReportsController < ApplicationController
    include WarehouseReportAuthorization
    include AjaxModalRails::Controller
    include ArelHelper
    include BaseFilters
    helper StructuredDataHelper
    include ActionView::Helpers::NumberHelper

    before_action :require_can_access_some_version_of_clients!, only: [:clients]
    before_action :require_my_project!, only: [:clients]
    before_action :require_can_publish_reports!, only: [:raw, :update]
    before_action :set_report, except: [:index, :create, :details, :clients]
    before_action :set_pdf_export, only: [:show]

    def index
      @filter.default_project_type_codes = report_class.default_project_type_codes
      @filter.comparison_pattern = :prior_fiscal_year
      PerformanceMeasurement::Goal.ensure_default
      @pagy, @reports = pagy(report_scope.ordered)
      @report = report_class.new(user_id: current_user.id)
      unless params[:filters].present?
        previous_report = report_scope.where(user_id: current_user.id).last
        @filter.update(previous_report.options) if previous_report
      end

      # Make sure the form will work
      filters
    end

    def show
      # Used for testing PDF generation
      # render 'show_pdf', layout: 'layouts/performance_report'
      @default_goal = PerformanceMeasurement::Goal.default_goal
      @report.include_in_published_version = false
      @report.include_in_summary_only_version = false
    end

    def create
      @report = report_class.new(
        user_id: current_user.id,
      )
      # If project_type_codes was explicitly passed as empty, respect that
      @filter.project_type_codes = [] if filter_params[:filters]&.key?(:project_type_codes) && filter_params[:filters][:project_type_codes].reject(&:blank?).blank?

      @report.filter = @filter

      @report.update_goal_configuration!
      @report.save!
      ::WarehouseReports::GenericReportJob.perform_later(
        user_id: current_user.id,
        report_class: @report.class.name,
        report_id: @report.id,
      )
      # Make sure the form will work
      filters
      respond_with(@report, location: performance_measurement_warehouse_reports_reports_path)
    end

    def destroy
      @report.destroy
      respond_with(@report, location: performance_measurement_warehouse_reports_reports_path)
    end

    def update
      path = publish_params[:path]
      if publish_params&.key?(:path)
        @report.update(path: path)
        respond_with(@report, location: path_to_report)
      elsif publish_params[:unpublish] == @report.generate_publish_url
        @report.unpublish!
        flash[:notice] = 'Report has been unpublished.'
        respond_with(@report, location: path_to_report)
      elsif publish_params[:published_url].present?
        @report.delay.publish!(current_user.id)
        flash[:notice] = 'Report publishing queued, please check the public link in a few minutes.'
        respond_with(@report, location: path_to_report)
      else
        redirect_to(action: :edit)
      end
    end

    def details
      @report = report_scope.find(params[:report_id].to_i)
      @key = params[:key].to_sym
    end

    def clients
      @key = params[:key].to_sym
      respond_to do |format|
        format.html {}
        format.xlsx do
          filename = "#{@report.detail_title_for(@key).tr(' ', '-').tr(',', '')}-#{Date.current.to_fs(:db)}.xlsx"
          headers['Content-Disposition'] = "attachment; filename=#{filename}"
        end
      end
    end

    def equity_analysis
      @equity_filters = params[:equity_filters]
      @analysis_builder = PerformanceMeasurement::EquityAnalysis::Builder.new(@equity_filters, @report, current_user)
      if @equity_filters.present?
        # if there are filters set errors
        flash[:error] = @analysis_builder.valid? ? '' : 'There was an error building the equity analysis.'
      end
      render :show
    end

    def provider_comparisons
      active_project_list = params[:active_project_list]&.to_sym || :my_projects
      @provider_comparison = PerformanceMeasurement::ProviderComparison.new(@report, current_user, active_project_list: active_project_list)
      respond_to do |format|
        format.html { render :show }
        format.xlsx do
          filename = "Provider-Comparisons-#{Date.current.to_fs(:db)}.xlsx"
          headers['Content-Disposition'] = "attachment; filename=#{filename}"
        end
      end
    end

    def reload_from_csv_authorization!
      require_can_publish_reports!
    end

    def details_params
      params.permit(
        :key,
      )
    end
    helper_method :details_params

    private def set_report
      @report = report_scope.find(params[:id].to_i)
    end

    private def report_scope
      report_class.visible_to(current_user)
    end

    private def report_class
      PerformanceMeasurement::Report
    end

    def filter_params
      site_coc_codes = GrdaWarehouse::Config.get(:site_coc_codes).presence&.split(/,\s*/)
      default_options = {
        sub_population: :clients,
        coc_codes: site_coc_codes,
        enforce_one_year_range: false,
      }
      return { filters: default_options } unless params[:filters].present?

      filters = params.permit(filters: report_class.known_params)
      filters[:filters][:coc_codes] ||= site_coc_codes
      filters[:filters][:start] = filters[:filters][:end].to_date - 1.years + 1.days
      filters[:filters][:enforce_one_year_range] = false
      filters
    end
    helper_method :filter_params

    private def filter_class
      ::Filters::FilterBase
    end

    private def flash_interpolation_options
      { resource_name: @report.title }
    end

    private def require_my_project!
      @report = report_scope.find(params[:report_id].to_i)
      @key = params[:key].to_sym
      @project = @report.my_projects(current_user, @key)[params[:project_id].to_i]

      not_authorized! unless @project.present?
    end

    private def set_pdf_export
      @pdf_export = PerformanceMeasurement::DocumentExports::ReportExport.new
    end

    def formatted_cell(cell, key, project_id: nil)
      if project_id.present? && key.to_s.include?('bed_details') && cell.is_a?(Array)
        value = cell.detect { |m| m.key?(project_id.to_s) }.try(:[], project_id.to_s)
        return value if value.present?
      end
      return view_context.structured_data_table(bed_detail_rows(cell)) if key.to_s.include?('bed_details') && cell.is_a?(Array)
      return view_context.structured_data_table(cell) if cell.is_a?(Array) || cell.is_a?(Hash)
      return view_context.yes_no(cell) if cell.in?([true, false])

      case key.to_s
      when /prior_living_situation$/
        HudHelper.util.living_situation(cell)
      when /_destination$/
        HudHelper.util.destination(cell)
      when /_days_/
        number_with_delimiter(cell)
      else
        cell
      end
    end
    helper_method :formatted_cell

    # Bed details are stored as [{ warehouse project id => days }]
    private def bed_detail_rows(details)
      details.flat_map(&:to_a).map do |project_id, days|
        { 'project' => bed_detail_project_name(project_id), 'days' => view_context.number_with_delimiter(days) }
      end
    end

    # A project the viewer can't see the name of, or one that no longer exists, shows the confidential name
    private def bed_detail_project_name(project_id)
      @bed_detail_project_names ||= {}
      @bed_detail_project_names[project_id.to_s] ||= GrdaWarehouse::Hud::Project.find_by(id: project_id)&.name(current_user) ||
        GrdaWarehouse::Hud::Project.confidential_project_name
    end

    def path_to_report
      performance_measurement_warehouse_reports_report_path(@report)
    end
    helper_method :path_to_report

    def publish_params
      params.require(:public_report).
        permit(:path, :published_url, :unpublish)
    end
  end
end
