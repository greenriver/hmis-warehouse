###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

module MaYyaReport::WarehouseReports
  class ReportsController < ApplicationController
    include WarehouseReportAuthorization
    include AjaxModalRails::Controller
    before_action :set_report, only: [:show, :destroy, :details, :reload_from_csv, :criteria]

    def index
      if params[:filter].present?
        @filter = MaYyaReport::Filter.new(user_id: current_user.id)
        @filter.update(filter_params.merge(user_id: current_user.id))
      else
        @filter = MaYyaReport::Filter.new(user_id: current_user.id, **default_filter_params)
      end
      @pagy, @reports = pagy(report_scope)
    end

    def create
      @filter = MaYyaReport::Filter.new(user_id: current_user.id).update(filter_params)

      if @filter.valid?
        @report = report_scope.create(user_id: @filter.user_id, options: report_options(@filter))
        ::WarehouseReports::GenericReportJob.perform_later(
          user_id: @filter.user_id,
          report_class: @report.class.name,
          report_id: @report.id,
        )
        redirect_to action: :index
      else
        @pagy, @reports = pagy(report_scope)
        render :index # Show validation errors
      end
    end

    def show
      respond_to do |format|
        format.html
        format.xlsx do
          filename = "#{@report.title} - #{Time.current.to_fs(:db)}.xlsx"
          headers['Content-Disposition'] = "attachment; filename=#{filename}"
        end
      end
    end

    def destroy
      @report.destroy
      flash[:notice] = 'Report removed.'
      redirect_to action: :index
    end

    def details
      return redirect_to(ma_yya_report_warehouse_reports_report_path(@report)) if @report.purged?

      cell = params[:cell].to_sym
      @cell_key = cell
      @cell = @report.label(cell)

      text = @report.cell_label(cell)
      @cell = "#{@cell}: #{text}" if text.present?

      @members = @report.cell(params[:cell]).members.preload(universe_membership: { service_history_enrollment: [:project] })
      @detail_columns = @report.detail_columns_for(cell)
      current_user.policy_context.preload_client_dependencies(@members.map { |member| member.universe_membership&.client_id })

      respond_to do |format|
        format.html {}
        format.xlsx do
          filename = "#{@report.title} #{@cell}.xlsx"
          headers['Content-Disposition'] = "attachment; filename=#{filename}"
        end
      end
    end

    def criteria
    end

    def report_class
      MaYyaReport::Report
    end

    def report_scope
      report_class.viewable_by(current_user).order(id: :desc)
    end
    helper_method :report_scope

    private def filter_params
      return [] unless params[:filter].present?

      permitted = params.require(:filter).permit(*MaYyaReport::Filter.new(user_id: current_user.id).known_params)
      permitted[:project_group_ids] = viewable_project_group_ids(permitted[:project_group_ids]) if permitted.key?(:project_group_ids)
      permitted
    end

    private def viewable_project_group_ids(ids)
      ids = Array(ids).compact_blank
      return [] if ids.empty?

      GrdaWarehouse::ProjectGroup.options_for_select(user: current_user, ids: ids).map(&:last)
    end

    private def default_filter_params
      last_report = report_scope.first
      day_in_last_quarter = Date.current - 90.days
      {
        start: day_in_last_quarter.beginning_of_quarter,
        end: day_in_last_quarter.end_of_quarter,
      }.merge(last_report&.options&.symbolize_keys || {})
    end

    def report_options(filter)
      filter.to_h.slice(*report_class.report_options)
    end

    private def set_report
      @report = report_scope.find(params[:id].to_i)
    end
  end
end
