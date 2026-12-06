###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

class HmisCsvImporter::ImporterExtensionsController < ApplicationController
  before_action :require_can_view_imports!
  before_action :require_can_manage_config!, only: [:update]
  before_action :set_data_source

  def edit
  end

  def update
    config = {
      import_aggregators: {},
      import_cleanups: {},
      pre_process_hooks: {},
    }
    allowed_extensions.each do |extension|
      next unless params[:extensions][extension.to_s] == '1'

      config.deep_merge!(extension.enable) do |_, v1, v2|
        v1 + v2
      end
    end

    @data_source.update(config)

    flash[:notice] = 'Configuration updated'
    redirect_to action: :edit
  end

  def allowed_extensions
    @allowed_extensions = [
      HmisCsvImporter::HmisCsvCleanup::ForceValidEnrollmentCoc,
      HmisCsvImporter::HmisCsvCleanup::MoveInOutsideEnrollment,
      HmisCsvImporter::HmisCsvCleanup::PrependProjectId,
      HmisCsvImporter::HmisCsvCleanup::AppendProjectId,
      HmisCsvImporter::HmisCsvCleanup::PrependOrganizationId,
      HmisCsvImporter::HmisCsvCleanup::AppendOrganizationId,
      HmisCsvImporter::Aggregated::CombineEnrollments,
      HmisCsvImporter::HmisCsvCleanup::DeleteEmptyEnrollments,
      HmisCsvImporter::HmisCsvCleanup::EnforceRelationshipToHoh,
      HmisCsvImporter::HmisCsvCleanup::ForcePrioritizedPlacementStatus,
      HmisCsvImporter::HmisCsvCleanup::FixBlankHouseholdIds,
      HmisCsvImporter::HmisCsvCleanup::FixMissingTotalMonthlyIncome,
      HmisCsvImporter::HmisCsvCleanup::FixIncomeFromAnySource,
      HmisCsvImporter::HmisCsvCleanup::FixBenefitsFromAnySource,
      HmisCsvImporter::HmisCsvCleanup::FixInsuranceFromAnySource,
      HmisCsvImporter::HmisCsvCleanup::MakeSoleMemberHoh,
      HmisCsvImporter::HmisCsvCleanup::KeepCurrentLivingSituationsOutsideExportRange,
      HmisCsvImporter::PostIngestCleanup::FixIncorrectPersonalIdReferences,
      HmisCsvImporter::Loader::HudKeyRemapper,
      HmisCsvImporter::Loader::UnlinkedRecordFilter,
      HmisCsvImporter::Loader::CurrentLivingSitIdRegenerator,
    ].sort_by(&:associated_model).
      freeze
  end
  helper_method :allowed_extensions

  def set_data_source
    @data_source = GrdaWarehouse::DataSource.editable_by(current_user).find(params[:id].to_i)
  end
end
