###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

class HmisCsvImporter::ImporterRestartsController < ApplicationController
  before_action :require_can_view_imports!
  before_action :require_can_upload_hud_zips!

  SUPERSEDED_MESSAGE = 'A later import for this data source has completed, so this import cannot be resumed.'

  def update
    @import = GrdaWarehouse::ImportLog.viewable_by(current_user).
      find(params[:id].to_i)
    raise ActiveRecord::RecordNotFound unless @import.data_source.directly_viewable_by?(current_user, permission: :can_upload_hud_zips)

    paused_logs = HmisCsvImporter::Importer::ImporterLog.where(id: @import.importer_log_id, status: 'paused')
    importer_log = paused_logs.first!
    if importer_log.superseded_by_later_import?
      flash[:alert] = SUPERSEDED_MESSAGE
      redirect_to(import_path(@import))
      return
    end

    # A conditional update_all, not read-then-update, so concurrent requests can't both queue a resume.
    resumed = paused_logs.update_all(status: 'resuming', completed_at: nil, updated_at: Time.current)
    raise ActiveRecord::RecordNotFound unless resumed == 1

    @import.update(completed_at: nil)
    ::Importing::HudZip::ResumeHmisImportJob.perform_later(import_id: @import.id)
    flash[:notice] = "Resuming import for #{@import.data_source.name}"
    redirect_to(data_source_uploads_path(data_source_id: @import.data_source_id))
  end
end
