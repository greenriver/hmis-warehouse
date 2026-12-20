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
    unless job
      raise ActiveRecord::RecordNotFound if @import.upload&.delayed_job.present? && @import.import_job.nil?

      return not_running
    end

    # The importer writes its importing or paused status under this same row lock, so a stop is
    # either recorded before ingest starts or the import pauses, or it is refused here.
    outcome = begin
      job.with_lock do
        @import.reload
        if job.cancellation_requested_at.present?
          :already_requested
        elsif @import.past_stop_cutoff?
          :unavailable
        elsif @import.stoppable_job.nil?
          :not_running
        else
          job.update!(cancellation_requested_at: Time.current)
          :requested
        end
      end
    rescue ActiveRecord::RecordNotFound
      :not_running
    end

    case outcome
    when :not_running
      return not_running
    when :already_requested
      flash[:notice] = 'A stop was already requested for this import.'
      return redirect_to(import_path(@import))
    when :unavailable
      flash[:alert] = HmisCsvImporter::Importer::ImporterLog::STOP_UNAVAILABLE
      return redirect_to(import_path(@import))
    end

    Rails.logger.info("Stop requested for import #{@import.id} (data source #{@import.data_source_id}) by user #{user_for_paper_trail} (#{current_user.name})")
    flash[:notice] = "Stop requested for the import from #{ERB::Util.html_escape(@import.data_source.name)}. " \
      'It stops at its next checkpoint, before it writes to the warehouse. ' \
      'A file fetched from S3 is not fetched again until a new file arrives.'
    redirect_to(import_path(@import))
  end

  private def not_running
    flash[:notice] = 'This import is no longer running.'
    redirect_to(import_path(@import))
  end

  private def import_for_authorization
    @import_for_authorization ||= GrdaWarehouse::ImportLog.viewable_by(current_user).find(params[:id].to_i)
  end
end
