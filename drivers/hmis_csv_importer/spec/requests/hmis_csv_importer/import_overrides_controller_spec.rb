###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'

RSpec.describe HmisCsvImporter::ImportOverridesController, type: :request do
  let!(:data_source) { create(:grda_warehouse_data_source) }
  let!(:other_data_source) { create(:grda_warehouse_data_source) }
  let!(:user) { create(:acl_user) }
  let!(:role) { create(:role, can_upload_hud_zips: true) }
  let!(:collection) { create(:collection) }
  let!(:own_project) { create(:grda_warehouse_hud_project, data_source_id: data_source.id, ProjectName: 'Own Original') }
  let!(:other_project) { create(:grda_warehouse_hud_project, data_source_id: other_data_source.id, ProjectName: 'Other Original') }
  let!(:own_override) { override_for(data_source, 'Own Replaced') }
  let!(:other_override) { override_for(other_data_source, 'Other Replaced') }

  def override_for(source, value)
    create(:import_override, data_source: source, file_name: 'Project.csv', replaces_column: 'ProjectName', replacement_value: value)
  end

  before do
    collection.set_viewables({ data_sources: [data_source.id] })
    setup_access_control(user, role, collection)
    sign_in user
  end

  describe 'DELETE destroy' do
    it 'deletes an override in a data source the user can upload to' do
      delete hmis_csv_importer_data_source_import_override_path(data_source, own_override)

      expect(HmisCsvImporter::ImportOverride.exists?(own_override.id)).to be(false)
    end

    it 'returns not found and keeps an override from another data source requested under a permitted one' do
      delete hmis_csv_importer_data_source_import_override_path(data_source, other_override)

      expect(response).to have_http_status(:not_found)
      expect(HmisCsvImporter::ImportOverride.exists?(other_override.id)).to be(true)
    end

    it 'returns not found and keeps the override for a data source the user cannot upload to' do
      delete hmis_csv_importer_data_source_import_override_path(other_data_source, other_override)

      expect(response).to have_http_status(:not_found)
      expect(HmisCsvImporter::ImportOverride.exists?(other_override.id)).to be(true)
    end
  end

  describe 'PATCH apply' do
    it 'applies an override in a data source the user can upload to' do
      patch apply_hmis_csv_importer_data_source_import_override_path(data_source, own_override)

      expect(own_project.reload.ProjectName).to eq('Own Replaced')
    end

    it 'returns not found and leaves warehouse rows unchanged for an override from another data source requested under a permitted one' do
      patch apply_hmis_csv_importer_data_source_import_override_path(data_source, other_override)

      expect(response).to have_http_status(:not_found)
      expect(other_project.reload.ProjectName).to eq('Other Original')
    end

    it 'returns not found and leaves warehouse rows unchanged for a data source the user cannot upload to' do
      patch apply_hmis_csv_importer_data_source_import_override_path(other_data_source, other_override)

      expect(response).to have_http_status(:not_found)
      expect(other_project.reload.ProjectName).to eq('Other Original')
    end
  end

  describe 'GET index' do
    it 'returns not found for a data source the user cannot upload to' do
      get hmis_csv_importer_data_source_import_overrides_path(other_data_source)

      expect(response).to have_http_status(:not_found)
    end
  end
end
