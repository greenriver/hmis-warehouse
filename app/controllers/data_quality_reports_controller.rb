###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

class DataQualityReportsController < ApplicationController
  include AjaxModalRails::Controller
  include WarehouseReports::PiiDetailRows
  helper DataQualityReportsHelper
  before_action :require_valid_token_or_report_access!, except: [:index]
  before_action :require_valid_token_or_project_access!

  before_action :set_project
  before_action :set_report, except: [:index]
  before_action :set_support_path, only: [:show]
  before_action :set_report_keys, only: [:show]

  def show
    @per_page_js = ['data_quality_report']
    @modal_size = :xl
    @utilization_grades = utilization_grade_scope.
      order(percentage_over_low: :asc)

    @missing_grades = missing_grade_scope.
      order(percentage_low: :asc)

    # The view is versioned using the model name
    render @report.model_name.element.to_sym
  end

  def index
    @reports = @project.data_quality_reports.order(started_at: :desc)
  end

  def answers
    @key = params[:key].to_s
    @data = @report.report&.[](@key)
    if @key.blank? || @data.blank?
      render json: @report.report
    else
      respond_to do |format|
        format.html do
          render json: @data
        end
        format.js do
          render json: @data
        end
      end
    end
  end

  def support
    not_authorized! unless can_view_dq_drilldowns?

    @modal_size = :xl

    if params[:individual].present?
      @data = @report.support_for(support_params)

      if !current_user.can_view_confidential_project_names? && @data[:headers].include?('Project ID')
        project_id_col = @data[:headers].find_index('Project ID')
        project_name_col = @data[:headers].find_index('Project')
        @data[:counts].each_with_index do |row, i|
          @data[:counts][i][project_name_col] = GrdaWarehouse::Hud::Project.confidential_project_name if confidential_project_ids.include?(row[project_id_col])
        end
      end

      @details_title = @data[:title] || 'Supporting Data'
      @method = params[:method]
      respond_to do |format|
        format.xlsx do
          @data[:counts] = redact_support_rows(@data, mode: :download)
          render support_render_path, filename: "support-#{@method}.xlsx"
        end
        format.html do
          @data[:counts] = redact_support_rows(@data, mode: :browse)
          set_client_path
          # The view is versioned using the model name
          layout = if request.xhr?
            ajax_modal_layout
          else
            'application'
          end
          render support_render_path, layout: layout
        end
        format.js {}
      end
    else
      legacy_support
    end
  end

  # Drilldowns list clients, so they require can_view_clients on at least one of the report's projects.
  helper_method def can_view_dq_drilldowns?
    return @can_view_dq_drilldowns if defined?(@can_view_dq_drilldowns)

    projects = @report.projects.to_a
    current_user.policy_context.preload_project_dependencies(projects.map(&:id))
    @can_view_dq_drilldowns = projects.any? { |project| current_user.policy_for(project).can_view_clients? }
  end

  def describe_computations
    path = "app/views/data_quality_reports/#{@report.model_name.element}/project/README.md"
    description = File.read(path)
    markdown = Redcarpet::Markdown.new(::TranslatedHtml)
    markdown.render(description)
  end
  helper_method :describe_computations

  def set_client_path
    @client_path = [:destination, :source_client]
  end

  def support_render_path
    "data_quality_reports/#{@report.model_name.element}/project/support"
  end

  def set_report_keys
    @report_keys = {
      project_id: @project.id,
      id: @report.id,
      individual: true,
    }
    @report_keys[:notification_id] = notification_id if notification_id
  end

  def set_support_path
    @support_path = [:project, :data_quality_report]
    @support_path = [:notification] + @support_path if notification_id
    @support_path = [:support] + @support_path
  end

  def legacy_support
    @key = params[:key].to_s
    if @key.blank?
      head :not_found
    else
      support = @report.support
      @data = support[@key].with_indifferent_access
      respond_to do |format|
        format.xlsx do
          @data[:counts] = redact_support_rows(@data, mode: :download)
          render xlsx: 'index', filename: "support-#{@key}.xlsx"
        end
        format.html do
          @data[:counts] = redact_support_rows(@data, mode: :browse)
          render layout: ajax_modal_layout if params[:layout].present? && params[:layout] == 'false'
        end
        format.js {}
      end
    end
  end

  # Redacts each row with the viewer's PII policy for the row's project. Rows with no
  # project to check get no PII.
  private def redact_support_rows(data, mode:)
    headers = data[:headers]
    project_id_index = headers.find_index('Project ID')
    rows = data[:counts]
    project_ids = rows.map { |row| support_row_project_id(row, project_id_index) }
    context = current_user.policy_context
    context.preload_client_dependencies(rows.map { |row| row[0] })
    context.preload_project_dependencies(project_ids.compact.uniq)

    rows.zip(project_ids).map do |row, project_id|
      if project_id
        redact_pii_in_row(row, headers: headers, user: current_user, mode: mode, project_id: project_id)
      else
        redact_pii_in_row(row, headers: headers, user: current_user, mode: mode, policy: GrdaWarehouse::AuthPolicies::DenyPiiPolicy.instance)
      end
    end
  end

  private def support_row_project_id(row, project_id_index)
    return fallback_pii_project_id unless project_id_index

    Integer(row[project_id_index], exception: false)
  end

  private def fallback_pii_project_id
    @project&.id
  end

  def support_params
    params.permit(
      :selected_project_group_id,
      :selected_project_id,
      :method,
      :title,
      :layout,
      :column,
      :metric,
    )
  end

  def report_scope
    GrdaWarehouse::WarehouseReports::Project::DataQuality::Base
  end

  def project_scope
    project_source.viewable_by current_user
  end

  def project_source
    GrdaWarehouse::Hud::Project
  end

  def set_report
    @report = report_scope.where(project_id: params[:project_id].to_i).find(params[:id].to_i)
  end

  def set_project
    @project = project_source.find(params[:project_id].to_i)
  end

  def notification_id
    params[:notification_id]
  end
  helper_method :notification_id

  def require_valid_token_or_report_access!
    if notification_id.present?
      token = GrdaWarehouse::ReportToken.find_by_token(notification_id)
      raise ActionController::RoutingError, 'Not Found' if token.blank?
      return true if token.valid_for?(report_id: params[:id], user: current_user)
    else
      set_report
      report_viewable = GrdaWarehouse::WarehouseReports::ReportDefinition.where(url: 'warehouse_reports/project/data_quality').viewable_by(current_user).exists?
      return true if report_viewable && (can_view_all_reports? || @report.requestor_id == current_user.id)

      not_authorized!
      return
    end
    raise ActionController::RoutingError, 'Not Found'
  end

  def require_valid_token_or_project_access!
    if notification_id.present?
      token = GrdaWarehouse::ReportToken.find_by_token(notification_id)
      raise ActionController::RoutingError, 'Not Found' if token.blank?
      return true if token.valid_for?(report_id: params[:id], user: current_user)
    else
      set_project
      project_viewable = project_scope.where(id: @project.id).exists?
      return true if project_viewable

      not_authorized!
      return
    end
    raise ActionController::RoutingError, 'Not Found'
  end

  def missing_grade_scope
    missing_grade_source.all
  end

  def missing_grade_source
    GrdaWarehouse::Grades::Missing
  end

  def utilization_grade_scope
    utilization_grade_source.all
  end

  def utilization_grade_source
    GrdaWarehouse::Grades::Utilization
  end

  def confidential_project_ids
    projects = Rails.cache.fetch('confidential_project_ids', expires_in: 2.minutes) do
      GrdaWarehouse::Hud::Project.confidential.pluck(:id).to_set
    end
    projects
  end
end
