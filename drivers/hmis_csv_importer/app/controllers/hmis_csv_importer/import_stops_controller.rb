###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

class HmisCsvImporter::ImportStopsController < ApplicationControllerV2
  authorize_with { current_user.policy_for(import_for_authorization.data_source).can_stop_imports? == true }

  def update
    @import = import_for_authorization
    raise ActiveRecord::RecordNotFound unless @import.running_import_job

    if @import.past_stop_cutoff?
      flash[:alert] = HmisCsvImporter::Importer::ImporterLog::STOP_UNAVAILABLE
      return redirect_to(import_path(@import))
    end

    job = @import.stoppable_job
    raise ActiveRecord::RecordNotFound unless job

    # Lock and recheck so two simultaneous requests set the flag once.
    job.with_lock do
      raise ActiveRecord::RecordNotFound unless job.cancellable?

      job.update!(cancellation_requested_at: Time.current)
    end

    Rails.logger.info("Stop requested for import #{@import.id} (data source #{@import.data_source_id}) by user #{user_for_paper_trail} (#{current_user.name})")
    flash[:notice] = "Stop requested for the import from #{@import.data_source.name}. " \
      'It stops at its next checkpoint, before it writes to the warehouse; a request that arrives as it starts writing is not applied. ' \
      'A file fetched from S3 is not fetched again until a new file arrives.'
    redirect_to(import_path(@import))
  end

  private def import_for_authorization
    @import_for_authorization ||= GrdaWarehouse::ImportLog.viewable_by(current_user).find(params[:id].to_i)
  end
end
