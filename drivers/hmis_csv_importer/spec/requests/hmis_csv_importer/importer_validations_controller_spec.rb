###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'

RSpec.describe HmisCsvImporter::ImporterValidationsController, type: :request do
  let!(:data_source) { create(:grda_warehouse_data_source) }
  let!(:other_data_source) { create(:grda_warehouse_data_source) }
  let!(:user) { create(:acl_user) }
  let!(:role) { create(:role, can_view_imports: true) }
  let!(:collection) { create(:collection) }
  let!(:own_log) { create(:hmis_csv_importer_log, data_source: data_source, version: '2024') }
  let!(:other_log) { create(:hmis_csv_importer_log, data_source: other_data_source, version: '2024') }
  let!(:own_source_row) do
    HmisCsvTwentyTwentyFour::Loader::Enrollment.create!(
      EnrollmentID: 'E-OWN', PersonalID: 'P-OWN', ProjectID: 'PR-1', EntryDate: Date.current,
      HouseholdID: 'H-1', data_source_id: data_source.id, loaded_at: Time.current, loader_id: 1
    )
  end
  let!(:other_source_row) do
    HmisCsvTwentyTwentyFour::Loader::Enrollment.create!(
      EnrollmentID: 'E-OTHER', PersonalID: 'P-OTHER', ProjectID: 'PR-1', EntryDate: Date.current,
      HouseholdID: 'H-1', data_source_id: other_data_source.id, loaded_at: Time.current, loader_id: 1
    )
  end

  before do
    create(:grda_warehouse_import_log, data_source: data_source, importer_log_id: own_log.id)
    create(:grda_warehouse_import_log, data_source: other_data_source, importer_log_id: other_log.id)
    collection.set_viewables({ data_sources: [data_source.id] })
    setup_access_control(user, role, collection)
    sign_in user

    create(:hmis_csv_import_inclusion_validation, importer_log_id: own_log.id, source_id: own_source_row.id)
    create(:hmis_csv_import_inclusion_validation, importer_log_id: other_log.id, source_id: other_source_row.id)
  end

  describe 'GET download' do
    it 'sends the validation workbook for an import the user can view' do
      get hmis_csv_importer_importer_validation_download_path(own_log, 'Enrollment', format: :xlsx)

      expect(response).to have_http_status(:ok)
      expect(response.headers['Content-Disposition']).to include('Enrollment_errors.xlsx')
    end

    it 'returns not found for an import in a data source the user cannot view' do
      get hmis_csv_importer_importer_validation_download_path(other_log, 'Enrollment', format: :xlsx)

      expect(response).to have_http_status(:not_found)
      expect(response.headers['Content-Disposition'].to_s).not_to include('Enrollment_errors.xlsx')
      expect(response.media_type.to_s).not_to include('spreadsheetml')
    end
  end

  describe 'GET show' do
    it 'renders the validation flags page for an import the user can view' do
      get hmis_csv_importer_importer_validation_path(own_log, file: 'Enrollment')

      expect(response).to have_http_status(:ok)
      expect(response.body).to include('E-OWN')
      expect(response.body).not_to include('E-OTHER')
    end

    it 'returns not found for an import in a data source the user cannot view' do
      get hmis_csv_importer_importer_validation_path(other_log, file: 'Enrollment')

      expect(response).to have_http_status(:not_found)
    end
  end
end
