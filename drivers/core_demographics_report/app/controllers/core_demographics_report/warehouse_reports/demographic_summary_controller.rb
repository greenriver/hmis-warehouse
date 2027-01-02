###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

module CoreDemographicsReport::WarehouseReports
  class DemographicSummaryController < ApplicationController
    include WarehouseReportAuthorization
    include AjaxModalRails::Controller
    include ArelHelper
    include BaseFilters
    extend BackgroundRenderAction

    before_action :require_can_access_some_version_of_clients!, only: [:details]
    before_action :set_report
    before_action :set_pdf_export
    before_action -> { add_kb_page_topics('demographic-summary-report', 'report-filters') }

    background_render_action(:render_section, ::BackgroundRender::DemographicSummaryReportJob) do
      {
        partial: params.require(:partial).underscore,
        filters: @filter.for_params[:filters].to_json,
        user_id: current_user.id,
      }
    end

    background_render_action(:render_detail_section, ::BackgroundRender::DemographicSummaryDetailReportJob) do
      {
        filters: @filter.for_params[:filters].to_json,
        key: params[:key],
        user_id: current_user.id,
      }
    end

    def index
      @pdf_export = CoreDemographicsReport::DemographicSummary::DocumentExports::DemographicSummaryExport.new
      @excel_export = CoreDemographicsReport::DemographicSummary::DocumentExports::DemographicSummaryExcelExport.new
      respond_to do |format|
        format.html {}
        format.xlsx do
          filename = "#{Translation.translate('Demographic Summary')} - #{Time.current.to_fs(:db)}.xlsx"
          headers['Content-Disposition'] = "attachment; filename=#{filename}"
        end
      end
    end

    def details
      @key = params[:key]
      @sub_key = params[:sub_key]
      respond_to do |format|
        format.html {}
        format.xlsx do
          filename = "#{Translation.translate('Demographic Summary')} Support for #{@report.support_title(@key).gsub(',', '')} - #{Time.current.to_fs(:db)}.xlsx"
          headers['Content-Disposition'] = "attachment; filename=#{filename}"
        end
      end
    end

    private def set_report
      @report = report_class.new(@filter)
      if @report.include_comparison?
        @comparison = report_class.new(@comparison_filter)
      else
        @comparison = @report
      end
    end

    private def report_class
      CoreDemographicsReport::DemographicSummary::Report
    end

    def section
      @section = @report.class.available_section_types.detect do |m|
        m == params.require(:partial).underscore
      end
      @section = 'overall' if @section.blank? && params.require(:partial) == 'overall'

      raise 'Rollup not in allowlist' unless @section.present?

      if @report.section_ready?(@section)
        @section = @report.section_subpath + @section
        render partial: @section, layout: false if request.xhr?
      else
        render_to_string(partial: @section, layout: false)
        render status: :accepted, plain: 'Loading'
      end
    end

    def filter_params
      params.permit(filters: @filter.known_params)
    end
    helper_method :filter_params

    private def filter_class
      ::Filters::FilterBase
    end

    private def set_pdf_export
      @pdf_export = CoreDemographicsReport::DemographicSummary::DocumentExports::DemographicSummaryExport.new
    end
  end
end
