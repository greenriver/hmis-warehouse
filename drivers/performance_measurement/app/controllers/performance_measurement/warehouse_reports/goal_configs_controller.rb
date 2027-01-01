###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

module PerformanceMeasurement::WarehouseReports
  class GoalConfigsController < ApplicationController
    include WarehouseReportAuthorization
    include AjaxModalRails::Controller
    include ArelHelper
    before_action :set_goal, only: [:edit, :update, :destroy, :duplicate]
    before_action -> { add_kb_page_topics('coc-performance-measurement') }

    def index
      @default_goal = goal_source.ensure_default
      @goals = goal_source.default_first
    end

    def edit
      @pit_counts = @goal.pit_counts.order(pit_date: :desc)
      @spms = @goal.static_spms.order(report_start: :desc, report_end: :desc)
    end

    def create
      @goal = goal_source.create(coc_code: 'Un-Set')
      respond_with(@goal, location: edit_performance_measurement_warehouse_reports_goal_config_path(@goal))
    end

    def update
      @goal.update!(goal_params)
      @goal.enforce_activation!
      respond_with(@goal, location: performance_measurement_warehouse_reports_goal_configs_path)
    end

    def destroy
      @goal.destroy
      respond_with(@goal, location: performance_measurement_warehouse_reports_goal_configs_path)
    end

    def duplicate
      new_goal = @goal.duplicate!
      respond_with(new_goal, location: performance_measurement_warehouse_reports_goal_configs_path)
    end

    private def set_goal
      @goal = goal_source.find(params[:id].to_i)
    end

    private def goal_source
      PerformanceMeasurement::Goal
    end

    def goal_params
      p = params.require(:goal).permit(
        :coc_code,
        :people,
        :capacity,
        :time_time,
        :time_time_homeless_and_ph,
        :time_stay,
        :time_move_in,
        :destination,
        :destination_so,
        :destination_homeless_plus,
        :destination_permanent,
        :recidivism_6_months,
        :recidivism_12_months,
        :recidivism_24_months,
        :income,
        :always_run_for_coc,
        :label,
        :active,
        :equity_analysis_visible,
        :provider_comparisons_visible,
        :approaching_threshold_percent,
      )
      p[:coc_code] = :default if p[:coc_code].blank?
      p
    end

    private def flash_interpolation_options
      { resource_name: 'Performance Measurement Goal Configuration' }
    end
  end
end
