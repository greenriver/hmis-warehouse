###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

class HmisCsvImporter::ImporterRestartsController < ApplicationController
  before_action :require_can_view_imports!

  def update
    @import = GrdaWarehouse::ImportLog.viewable_by(current_user).
      find(params[:id].to_i)
    unless @import.resumable?
      flash[:alert] = Translation.translate('Only a paused import from a supported HMIS CSV version can be resumed.')
      redirect_to(import_path(@import))
      return
    end

    @import.update(completed_at: nil)
    importer_log = @import.importer_log
    importer_log.update(status: :resuming, completed_at: nil)
    ::Importing::HudZip::ResumeHmisImportJob.perform_later(import_id: @import.id)
    flash[:notice] = "Resuming import for #{@import.data_source.name}"
    redirect_to(data_source_uploads_path(data_source_id: @import.data_source_id))
  end
end
