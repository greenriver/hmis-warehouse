###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

class HmisCsvTwentyTwenty::ImporterErrorsController < ApplicationController
  include HmisCsvTwentyTwenty::ValidationFiltering
  before_action :require_can_view_imports!

  def show
    importer_log = HmisCsvTwentyTwenty::Importer::ImporterLog.find(params[:id].to_i)
    @import = GrdaWarehouse::ImportLog.viewable_by(current_user).
      find_by(importer_log_id: importer_log.id)
    raise ActiveRecord::RecordNotFound unless @import

    @filename = detect_filename
    @klass = HmisCsvTwentyTwenty::Importer::Importer.importable_files[@filename]
    @data_source = @import.data_source

    @errors = importer_log.import_errors.where(HmisCsvTwentyTwenty::Importer::ImportError.arel_table[:source_type].lower.matches(pattern))
    @pagy, @errors = pagy(@errors, items: 200)
  end
end
