###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

module BostonReports::WarehouseReports
  class CommunityOfOriginsController < ApplicationController
    include WarehouseReportAuthorization
    include AjaxModalRails::Controller
    include BaseFilters
    extend BackgroundRenderAction

    before_action :set_report
    before_action :set_pdf_export
    before_action -> { add_kb_page_topics('community-of-origin-report', 'report-filters') }

    background_render_action(:render_section, ::BackgroundRender::CommunityOfOriginReportJob) do
      {
        partial: params.require(:partial).underscore,
        filters: @filter.for_params[:filters].to_json,
        user_id: current_user.id,
      }
    end

    def index
      # Enable to test PDF generation
      # render 'index_pdf', layout: 'layouts/pdf_with_map'
    end

    private def set_report
      @report = report_class.new(@filter)
    end

    private def report_class
      BostonReports::CommunityOfOrigin
    end

    def filter_params
      return report_class.default_filter_options unless params[:filters].present?

      params.permit(filters: @filter.known_params)
    end
    helper_method :filter_params

    private def filter_class
      ::Filters::FilterBase
    end

    private def set_pdf_export
      @pdf_export = BostonReports::DocumentExports::CommunityOfOriginPdfExport.new
    end
  end
end
