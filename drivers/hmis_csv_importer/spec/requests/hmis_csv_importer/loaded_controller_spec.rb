###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'

RSpec.describe HmisCsvImporter::LoadedController, type: :request do
  let!(:data_source) { create(:grda_warehouse_data_source) }
  let!(:other_data_source) { create(:grda_warehouse_data_source) }
  let!(:user) { create(:acl_user) }
  let!(:role) { create(:role, can_view_imports: true) }
  let!(:collection) { create(:collection) }
  let!(:own_loader_log) { HmisCsvImporter::Loader::LoaderLog.create!(data_source_id: data_source.id, status: :loaded, summary: { 'Enrollment.csv' => {} }, version: '2024') }
  let!(:other_loader_log) { HmisCsvImporter::Loader::LoaderLog.create!(data_source_id: other_data_source.id, status: :loaded, summary: { 'Enrollment.csv' => {} }, version: '2024') }

  before do
    create(:grda_warehouse_import_log, data_source: data_source, loader_log_id: own_loader_log.id)
    create(:grda_warehouse_import_log, data_source: other_data_source, loader_log_id: other_loader_log.id)
    collection.set_viewables({ data_sources: [data_source.id] })
    setup_access_control(user, role, collection)
    sign_in user
  end

  describe 'GET show' do
    it 'renders the loaded rows for an import the user can view' do
      HmisCsvTwentyTwentyFour::Loader::Enrollment.create!(
        EnrollmentID: 'E-OWN', PersonalID: 'P-OWN', ProjectID: 'PR-1', EntryDate: Date.current,
        HouseholdID: 'H-1', data_source_id: data_source.id, loaded_at: Time.current, loader_id: own_loader_log.id,
      )

      get hmis_csv_importer_loaded_path(own_loader_log, file: 'Enrollment.csv')

      expect(response.body).to include('E-OWN')
    end

    it 'returns not found for an import in a data source the user cannot view' do
      HmisCsvTwentyTwentyFour::Loader::Enrollment.create!(
        EnrollmentID: 'E-OTHER', PersonalID: 'P-OTHER', ProjectID: 'PR-1', EntryDate: Date.current,
        HouseholdID: 'H-1', data_source_id: other_data_source.id, loaded_at: Time.current, loader_id: other_loader_log.id,
      )

      get hmis_csv_importer_loaded_path(other_loader_log, file: 'Enrollment.csv')

      expect(response).to have_http_status(:not_found)
    end
  end
end
