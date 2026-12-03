###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

module WarehouseReports
  class HmisExportsController < ApplicationController
    include WarehouseReportAuthorization
    before_action :require_can_export_hmis_data!
    before_action :set_export, only: [:show, :destroy, :cancel, :edit, :update]
    before_action :set_jobs, only: [:index, :running, :create]
    before_action :set_exports, only: [:index, :running, :create]

    def index
      @filter = ::Filters::HmisExport.new(user_id: current_user.id)
      @filter.update(report_params.merge(user_id: current_user.id)) if params[:filter].present?
      @per_page_js = ['custom_file_exports']
    end

    def running
    end

    JOB_HANDLER_PERMITTED_CLASSES = [ActiveJob::QueueAdapters::DelayedJobAdapter::JobWrapper, Symbol, Date, Time].freeze

    def set_jobs
      jobs = Delayed::Job.jobs_for_class(::Filters::HmisExport.job_classes).order(run_at: :desc)
      @job_reports = jobs.filter_map do |job|
        job_data = YAML.safe_load(
          job.handler,
          permitted_classes: JOB_HANDLER_PERMITTED_CLASSES,
          aliases: true,
        ).job_data
        # Deserialize so ActiveJob-wrapped values (e.g. symbols such as sub_population) come back as Ruby objects.
        parameters = ActiveJob::Arguments.deserialize(job_data['arguments']).first
        parameters[:project_ids] = parameters.delete(:projects)
        report = GrdaWarehouse::HmisExport.new(parameters)
        next unless queued_report_visible?(report)

        [job.run_at, report]
      rescue Psych::Exception => e
        Sentry.capture_exception(e)
        nil
      end
    end

    # Queued exports aren't saved yet, so this repeats export_scope's rules in Ruby.
    private def queued_report_visible?(report)
      can_view_all_reports? || report.user_id == current_user.id
    end

    def set_exports
      @exports = export_scope.ordered.
        for_list.
        preload(:recurring_hmis_export)
    end

    def create
      options = report_params.merge(user_id: current_user.id)
      # options that are specific to recurring exports should be stored on the recurring export, not the filter
      options = options.except(*recurrence_param_keys)
      # A version without a registered exporter falls back to the filter's default
      options = options.except(:version) unless options[:version].to_s.in?(::Filters::HmisExport.available_versions.map(&:version_str))
      @filter = ::Filters::HmisExport.new(options)
      if @filter.valid?
        frequency = recurrence_params[:every_n_days].to_i || 0
        if frequency.positive?
          recurring_export = GrdaWarehouse::RecurringHmisExport.create(recurrence_params.merge(user_id: current_user.id, options: @filter.to_h))
          unless recurring_export.persisted?
            flash.now[:error] = recurring_export.errors.full_messages.to_sentence
            return render :index
          end

          @filter.recurring_hmis_export_id = recurring_export.id
        end
        @filter.adjust_reporting_period
        if recurring_export&.s3_present? && ! recurring_export.s3_valid?
          flash.now[:error] = 'Invalid S3 Configuration'
          render :index
        else
          @filter.schedule_job(report_url: warehouse_reports_hmis_exports_url)

          redirect_to warehouse_reports_hmis_exports_path
        end
      else
        render :index
      end
    end

    def destroy
      @export.destroy
      respond_with @export, location: warehouse_reports_hmis_exports_path
    end

    def show
      zip = @export.hmis_zip
      # Use ActiveStorage version if we have it
      if zip.present?
        send_data(
          zip.download,
          type: zip.content_type,
          filename: @export.export_file_name,
        )
      else
        # fall-back to db attachment
        send_data(
          @export.content,
          filename: @export.export_file_name,
          type: @export.content_type,
          disposition: 'attachment',
        )
      end
    end

    def edit
      @recurrence = @export.recurring_hmis_export
      @filter = ::Filters::HmisExport.new(@recurrence.options.merge(user_id: current_user.id))
      @per_page_js = ['custom_file_exports']
    end

    def update
      @recurrence = @export.recurring_hmis_export

      # Update filter options (excluding recurrence-specific params)
      filter_options = report_params.except(*recurrence_param_keys)
      updated_options = @recurrence.options.merge(filter_options)

      # Update recurrence-specific options
      recurrence_options = recurrence_params.merge(user_id: current_user.id, options: updated_options)

      if @recurrence.update(recurrence_options)
        flash[:notice] = 'Recurring export options updated'
        redirect_to warehouse_reports_hmis_exports_path
      else
        @filter = ::Filters::HmisExport.new(@recurrence.options.merge(user_id: current_user.id))
        @per_page_js = ['custom_file_exports']
        render :edit
      end
    end

    def cancel
      @export.recurring_hmis_export.destroy if can_cancel? @export
      redirect_to warehouse_reports_hmis_exports_path
    end

    def can_cancel?(report)
      report.user_id == current_user.id || can_view_all_reports?
    end
    helper_method :can_cancel?

    def set_export
      @export = export_scope.find(params[:id].to_i)
    end

    def export_source
      ::GrdaWarehouse::HmisExport
    end

    def recurring_export_source
      ::GrdaWarehouse::RecurringHmisExport
    end

    def recurring_export_link_source
      ::GrdaWarehouse::RecurringHmisExportLink
    end

    def export_scope
      if can_view_all_reports?
        export_source.all
      else
        export_source.where(user_id: current_user.id)
      end
    end

    def report_params
      export_source.clean_params(
        params.require(:filter).permit(
          :version,
          :start_date,
          :end_date,
          :source_type,
          :enforce_project_date_scope,
          :hash_status,
          :period_type,
          :include_deleted,
          :directive,
          :faked_pii,
          :confidential,
          :reporting_range,
          :reporting_range_days,
          :reporting_range,
          :reporting_range_days,
          project_ids: [],
          project_group_ids: [],
          organization_ids: [],
          data_source_ids: [],
          coc_codes: [],
          custom_file_types: [],
        ),
      )
    end

    def recurrence_params
      export_source.clean_params(params.require(:filter).permit(*recurrence_param_keys))
    end

    private def recurrence_param_keys
      [
        :every_n_days,
        :reporting_range,
        :reporting_range_days,
        :s3_access_key_id,
        :s3_secret_access_key,
        :s3_region,
        :s3_bucket,
        :s3_prefix,
        :zip_password,
        :encryption_type,
      ]
    end

    def path_for_report(report)
      warehouse_reports_hmis_export_path(report)
    end
    helper_method :path_for_report

    def path_for_new
      warehouse_reports_hmis_exports_path
    end
    helper_method :path_for_new

    def flash_interpolation_options
      { resource_name: 'Export' }
    end
  end
end
