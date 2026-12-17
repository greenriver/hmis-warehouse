###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

class HmisCsvTwentyTwenty::LoaderErrorsController < ApplicationController
  before_action :require_can_view_imports!

  def show
    loader_log = HmisCsvTwentyTwenty::Loader::LoaderLog.find(params[:id].to_i)
    @filename = loader_log.summary.keys.detect { |v| v == params[:file] }
    @import = GrdaWarehouse::ImportLog.viewable_by(current_user).
      find_by(loader_log_id: loader_log.id)
    raise ActiveRecord::RecordNotFound unless @import

    @errors = loader_log.load_errors.where(file_name: @filename)
    @pagy, @errors = pagy(@errors, items: 200)
  end
end
