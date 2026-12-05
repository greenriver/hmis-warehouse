###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

class HmisCsvTwentyTwenty::LoadedController < ApplicationController
  before_action :require_can_view_imports!

  def show
    log = HmisCsvTwentyTwenty::Loader::LoaderLog.find(params[:id].to_i)
    @filename = log.summary.keys.detect { |v| v == params[:file] }
    @import = GrdaWarehouse::ImportLog.viewable_by(current_user).
      find_by(loader_log_id: log.id)
    raise ActiveRecord::RecordNotFound unless @import

    @klass = HmisCsvTwentyTwenty::Loader::LoaderLog.importable_files[@filename]
    @data = @klass.where(loader_id: log.id).
      order(@klass.hud_key => :asc)
    @data = @data.with_deleted if @klass.paranoid?
    @pagy, @data = pagy(@data, items: 500)
  end
end
