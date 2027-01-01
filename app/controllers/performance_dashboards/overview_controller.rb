###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

module PerformanceDashboards
  class OverviewController < BaseController
    before_action :set_report
    before_action :set_key, only: [:details]
    before_action :set_pdf_export
    before_action -> { add_kb_page_topics('report-filters') }
    # Household and Project Type Performance inherit from this controller
    before_action -> { add_kb_page_topics('client-performance-report') }, if: -> { controller_name == 'overview' }

    def index
    end

    def details
      @options = option_params[:filters]
      @breakdown = params.dig(:filters, :breakdown)
      @sub_key = params.dig(:filters, :sub_key)

      respond_to do |format|
        format.xlsx do
          @options[:export] = true
          render(
            xlsx: 'details',
            filename: "#{@report.support_title(@options)} - #{Time.current.to_s.delete(',')}.xlsx",
          )
        end
        format.html
      end
    end

    def download
      render xlsx: 'xlsx_download', filename: "#{@report.performance_type} Performance.xlsx"
    end

    private def option_params
      params.permit(
        filters: [
          :key,
          :sub_key,
          :age,
          :gender,
          :sex,
          :household,
          :veteran,
          :sub_population,
          :race,
          :ethnicity,
          :race_and_ethnicity,
          :project_type,
          :coc,
          :lot_homeless,
          :breakdown,
          :coordinated_assessment_living_situation_homeless,
          :inactivity_days,
        ],
      )
    end

    private def set_report
      @report = report_class.new(@filter)
      if @report.include_comparison?
        @comparison = report_class.new(@comparison_filter)
      else
        @comparison = @report
      end
    end

    private def filter_class
      ::Filters::PerformanceDashboard
    end

    private def set_key
      key_from_params = params.dig(:filters, :key).presence
      # FIXME: this may crash because key can be missing from params
      @key = report_class.detail_method(key_from_params)
    end

    private def set_pdf_export
      @pdf_export = GrdaWarehouse::DocumentExports::ClientPerformanceExport.new
    end

    private def report_class
      PerformanceDashboards::Overview
    end
  end
end
