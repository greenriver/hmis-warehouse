###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

class HmisCsvTwentyTwenty::ImportedController < ApplicationController
  before_action :require_can_view_imports!

  def show
    log = HmisCsvTwentyTwenty::Importer::ImporterLog.find(params[:id].to_i)
    @filename = HmisCsvTwentyTwenty::Importer::Importer.importable_files_map.keys.detect { |v| v == params[:file] }
    @import = GrdaWarehouse::ImportLog.viewable_by(current_user).
      find_by(importer_log_id: log.id)
    raise ActiveRecord::RecordNotFound unless @import

    @klass = HmisCsvTwentyTwenty::Importer::Importer.importable_files[@filename]
    @data = @klass.where(importer_log_id: log.id).
      order(@klass.hud_key => :asc)
    @pagy, @data = pagy(@data, items: 500)
  end
end
