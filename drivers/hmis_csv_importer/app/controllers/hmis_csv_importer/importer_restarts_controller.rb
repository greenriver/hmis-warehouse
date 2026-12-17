###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

class HmisCsvImporter::ImporterRestartsController < ApplicationController
  before_action :require_can_view_imports!
  before_action :require_can_upload_hud_zips!

  def update
    @import = GrdaWarehouse::ImportLog.viewable_by(current_user).
      find(params[:id].to_i)
    raise ActiveRecord::RecordNotFound unless current_user.policy_for(@import.data_source).can_resume_imports?
    raise ActiveRecord::RecordNotFound unless @import.resumable?

    paused_logs = HmisCsvImporter::Importer::ImporterLog.where(id: @import.importer_log_id, status: 'paused')
    # A conditional update_all, not read-then-update, so concurrent requests can't both queue a resume.
    resumed = paused_logs.update_all(status: 'resuming', completed_at: nil, updated_at: Time.current)
    raise ActiveRecord::RecordNotFound unless resumed == 1

    ::Importing::HudZip::ResumeHmisImportJob.perform_later(import_id: @import.id)
    flash[:notice] = "Resuming import for #{@import.data_source.name}"
    redirect_to(data_source_uploads_path(data_source_id: @import.data_source_id))
  end
end
