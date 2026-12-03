###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Resume Import link on a paused import log', type: :request do
  let!(:user) { create(:acl_user) }
  let!(:role) { create(:admin_role, can_view_imports: true) }
  let!(:data_source) { create(:source_data_source) }

  before do
    setup_access_control(user, role, Collection.system_collection(:data_sources))
    sign_in(user)
  end

  def paused_import(version:, loader_class:)
    upload = create(:grda_warehouse_upload, data_source: data_source, percent_complete: 100, completed_at: Time.current)
    loader_log = HmisCsvImporter::Loader::LoaderLog.create!(data_source_id: data_source.id, upload_id: upload.id, status: 'loaded', version: version, summary: {})
    importer_log = HmisCsvImporter::Importer::ImporterLog.create!(data_source_id: data_source.id, upload_id: upload.id, status: 'paused', version: version, summary: {})
    GrdaWarehouse::ImportLog.create!(
      type: 'HmisCsvImporter::ImportLog',
      data_source: data_source,
      upload_id: upload.id,
      loader_log_id: loader_log.id,
      importer_log_id: importer_log.id,
      files: [[loader_class, 'Client.csv']],
      summary: {},
      completed_at: 1.hour.ago,
    )
  end

  it 'shows Resume Import for a paused FY2026 import' do
    import = paused_import(version: '2026', loader_class: 'HmisCsvTwentyTwentySix::Loader::Client')

    get import_path(import)

    expect(response).to have_http_status(:ok)
    expect(response.body).to include('Paused for review', hmis_csv_importer_importer_restart_path(import))
  end

  it 'hides Resume Import for a paused FY2024 import with no stored version' do
    import = paused_import(version: nil, loader_class: 'HmisCsvTwentyTwentyFour::Loader::Client')

    get import_path(import)

    expect(response).to have_http_status(:ok)
    expect(response.body).to include('Paused for review')
    expect(response.body).not_to include(hmis_csv_importer_importer_restart_path(import))
  end
end
