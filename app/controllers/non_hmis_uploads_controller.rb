###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

class NonHmisUploadsController < ApplicationController
  before_action :require_can_upload_dashboard_extras!
  before_action :set_data_source

  def index
    attributes = GrdaWarehouse::NonHmisUpload.column_names - ['import_errors', 'content']
    @uploads = data_source_uploads.select(*attributes).
      order(created_at: :desc)
    @pagy, @uploads = pagy(@uploads)
  end

  def new
    @upload = upload_source.new
  end

  def show
    @upload = data_source_uploads.find(params[:id].to_i)
    send_data(@upload.file_data, type: @upload.content_type, filename: @upload.filename.presence || 'upload')
  end

  def create
    run_import = false
    # Prevent create if user forgot to include file
    unless upload_params[:file]
      @upload = upload_source.new
      flash[:alert] = Translation.translate('You must attach a file in the form.')
      render :new
      return
    end
    file = upload_params[:file]
    @upload = upload_source.new(
      upload_params.except(:file).merge(
        percent_complete: 0.0,
        data_source_id: @data_source.id,
        user_id: current_user.id,
      ),
    )
    # New uploads live entirely in ActiveStorage; the legacy `file` column is left
    # null and read only for rows that predate the migration.
    @upload.upload_file.attach(file)
    # Use the file type detected by Active Storage over the client-supplied one
    @upload.content_type = @upload.detected_content_type
    if @upload.save
      run_import = true
      flash[:notice] = Translation.translate('Upload queued to start.')
      redirect_to action: :index
    else
      flash[:alert] = Translation.translate('Upload failed to queue, did you attach a file?')
      render :new
    end
    return unless run_import

    job = Delayed::Job.enqueue Importing::NonHmisJob.new(upload: @upload, data_source_id: @upload.data_source_id)
    @upload.update(delayed_job_id: job.id)
  end

  private

  def upload_params
    params.require(:grda_warehouse_non_hmis_upload).
      permit(:file)
  end

  def data_source_source
    GrdaWarehouse::DataSource.non_hmis_uploadable_by(current_user)
  end

  def upload_source
    GrdaWarehouse::NonHmisUpload
  end

  def data_source_uploads
    upload_source.where(data_source_id: @data_source.id)
  end

  def set_data_source
    @data_source = data_source_source.find(params[:data_source_id].to_i)
  end
end
