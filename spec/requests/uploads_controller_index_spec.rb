###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'

RSpec.describe UploadsController, type: :request do
  let(:data_source) { create(:source_data_source) }
  let(:role) { create(:role, name: 'uploader', can_upload_hud_zips: true, can_view_projects: true) }
  let(:collection) { create(:collection) }
  let(:user) { create(:acl_user) }

  before do
    collection.set_viewables({ data_sources: [data_source.id] })
    setup_access_control(user, role, collection)
    sign_in user
  end

  def create_upload_with_import(importer_status:, loader_status: 'loaded')
    upload = create(:grda_warehouse_upload, data_source: data_source, percent_complete: 100, completed_at: Time.current)
    loader_log = HmisCsvImporter::Loader::LoaderLog.create!(data_source_id: data_source.id, upload_id: upload.id, status: loader_status)
    importer_log = HmisCsvImporter::Importer::ImporterLog.create!(data_source_id: data_source.id, upload_id: upload.id, status: importer_status)
    GrdaWarehouse::ImportLog.create!(
      type: 'HmisCsvImporter::ImportLog',
      data_source: data_source,
      upload_id: upload.id,
      loader_log_id: loader_log.id,
      importer_log_id: importer_log.id,
      files: [['HmisCsvTwentyTwentySix::Loader::Client', 'Client.csv']],
    )
  end

  def import_link_text(import_log)
    Nokogiri::HTML(response.body).at_css("a[href='#{import_path(id: import_log.id)}']").text.strip
  end

  describe 'GET index' do
    it 'links each HmisCsvImporter import to its log with the text for its state' do
      paused = create_upload_with_import(importer_status: 'paused')
      resuming = create_upload_with_import(importer_status: 'resuming')
      failed = create_upload_with_import(importer_status: 'completed', loader_status: 'failed')
      completed = create_upload_with_import(importer_status: 'completed')
      stopped = create_upload_with_import(importer_status: 'cancelled')

      get data_source_uploads_path(data_source)

      expect(response).to have_http_status(:ok)
      expect(import_link_text(paused)).to eq('Paused for review')
      expect(import_link_text(resuming)).to eq('Resuming...')
      expect(import_link_text(failed)).to eq('failed')
      expect(import_link_text(stopped)).to eq('Stopped')
      expect(import_link_text(completed)).to match(/\Aless than a minute -\s*\d{1,2}:\d{2} [ap]m to\s+\d{1,2}:\d{2} [ap]m\z/)
    end
  end
end
