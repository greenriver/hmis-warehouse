###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

module BuiltForZeroReport::WarehouseReports
  class BfzController < ApplicationController
    include WarehouseReportAuthorization
    include AjaxModalRails::Controller
    before_action :require_can_view_details!, only: [:details]
    before_action :set_report

    DETAIL_METHODS = [
      :actively_homeless,
      :housed,
      :lot_to_housing,
      :inactive,
      :ineligible,
      :newly_identified,
      :returned_from_housing,
      :returned_from_inactivity,
    ].freeze

    def index
      @show_api_button = BuiltForZeroReport::Credential.exists? && params[:report].present?
      return unless params[:commit] == 'Submit Report'

      BuiltForZeroReport.delay.submit_via_api!(@start_date, @end_date, user: current_user)
      flash[:notice] = 'Report queued, please check the BFZ website to confirm delivery.'
    end

    def details
      return head :not_found if @section.blank?

      # Take the method name from the allow-list, never from params, so no user value reaches public_send.
      detail_method = DETAIL_METHODS.detect { |method| method.to_s == report_params[:key].to_s }
      return head :not_found if detail_method.nil?

      @key = detail_method.to_s
      @data = @section.data.public_send(detail_method)
      return head :not_found if @data.nil?

      client_ids = @data.keys
      current_user.policy_context.preload_client_dependencies(client_ids)
      @clients = GrdaWarehouse::Hud::Client.where(id: client_ids).preload(:source_clients).index_by(&:id)
    end

    def set_report
      @start_date = report_params[:start_date]&.to_date || Date.current.prev_month.beginning_of_month
      @end_date = report_params[:end_date]&.to_date || Date.current.prev_month.end_of_month
      @section_key = report_params[:section]
      @section = sections[@section_key]&.new(@start_date, @end_date, user: current_user) if section_enabled?(@section_key)
    end

    def report_params
      return {} unless params[:report].present?

      params.require(:report).permit(
        :start_date,
        :end_date,
        :section,
        :key,
      )
    end
    helper_method :report_params

    private def can_view_details?
      current_user.can_access_some_version_of_clients?
    end
    helper_method :can_view_details?

    private def require_can_view_details!
      not_authorized! unless can_view_details?
    end

    private def section_enabled?(section_key)
      BuiltForZeroReport.sections.values.map(&:to_s).include?(section_key)
    end

    def sections
      BuiltForZeroReport.section_classes
    end
  end
end
