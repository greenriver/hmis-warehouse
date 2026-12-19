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
    job = @import.running_import_job
    raise ActiveRecord::RecordNotFound unless job

    # The importer writes its importing status under this same row lock, so a stop is either
    # recorded before ingest starts or refused here.
    outcome = job.with_lock do
      @import.importer_log&.reload if @import.has_attribute?('importer_log_id')
      if job.cancellation_requested_at.present?
        :already_requested
      elsif @import.past_stop_cutoff?
        :unavailable
      else
        raise ActiveRecord::RecordNotFound unless @import.stoppable_job

        job.update!(cancellation_requested_at: Time.current)
        :requested
      end
    end

    case outcome
    when :already_requested
      flash[:notice] = 'A stop was already requested for this import.'
      return redirect_to(import_path(@import))
    when :unavailable
      flash[:alert] = HmisCsvImporter::Importer::ImporterLog::STOP_UNAVAILABLE
      return redirect_to(import_path(@import))
    end

    Rails.logger.info("Stop requested for import #{@import.id} (data source #{@import.data_source_id}) by user #{user_for_paper_trail} (#{current_user.name})")
    flash[:notice] = "Stop requested for the import from #{@import.data_source.name}. " \
      'It stops at its next checkpoint, before it writes to the warehouse. ' \
      'A file fetched from S3 is not fetched again until a new file arrives.'
    redirect_to(import_path(@import))
  end

  private def import_for_authorization
    @import_for_authorization ||= GrdaWarehouse::ImportLog.viewable_by(current_user).find(params[:id].to_i)
  end
end
