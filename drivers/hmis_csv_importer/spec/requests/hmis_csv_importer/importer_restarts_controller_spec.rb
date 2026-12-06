###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'

RSpec.describe HmisCsvImporter::ImporterRestartsController, type: :request do
  include ActiveJob::TestHelper

  let!(:data_source) { create(:grda_warehouse_data_source) }
  let!(:other_data_source) { create(:grda_warehouse_data_source) }
  let!(:user) { create(:acl_user) }
  let(:role) { create(:role, can_view_imports: true, can_upload_hud_zips: true) }
  let!(:collection) { create(:collection) }
  let!(:paused_log) { create(:hmis_csv_importer_log, data_source: data_source, status: 'paused', completed_at: nil, version: '2026') }
  let!(:upload) { create(:grda_warehouse_upload, data_source: data_source) }
  let!(:paused_import) { create(:grda_warehouse_import_log, data_source: data_source, importer_log_id: paused_log.id, completed_at: Time.current, upload: upload, type: 'HmisCsvImporter::ImportLog') }

  def import_for(importer_log)
    create(:grda_warehouse_import_log, data_source: importer_log.data_source, importer_log_id: importer_log.id)
  end

  shared_context 'when the user can upload HUD zips only for another data source' do
    let(:role) { create(:role, can_view_imports: true) }

    before do
      upload_role = create(:role, can_upload_hud_zips: true)
      upload_collection = create(:collection)
      upload_collection.set_viewables({ data_sources: [other_data_source.id] })
      setup_access_control(user, upload_role, upload_collection)
    end
  end

  before do
    collection.set_viewables({ data_sources: [data_source.id] })
    setup_access_control(user, role, collection)
    sign_in user
  end

  context 'with a legacy user who can upload HUD zips for the data source' do
    let!(:user) do
      legacy_user = create(:user)
      role.add(legacy_user)
      access_group = create(:access_group)
      access_group.add(legacy_user)
      access_group.add_viewable(data_source)
      legacy_user
    end

    it 'shows the resume link and resumes the paused import' do
      get import_path(paused_import)
      expect(response.body).to include(hmis_csv_importer_importer_restart_path(paused_import))

      expect do
        put hmis_csv_importer_importer_restart_path(paused_import)
      end.to have_enqueued_job(Importing::HudZip::ResumeHmisImportJob).with(import_id: paused_import.id)

      expect(paused_log.reload.status).to eq('resuming')
    end
  end

  describe 'PUT update' do
    it 'resumes a paused import, leaving the import completed_at for the job to clear' do
      completed_at = paused_import.reload.completed_at

      expect do
        put hmis_csv_importer_importer_restart_path(paused_import)
      end.to have_enqueued_job(Importing::HudZip::ResumeHmisImportJob).with(import_id: paused_import.id)

      expect(paused_log.reload.status).to eq('resuming')
      expect(paused_log.completed_at).to be_nil
      expect(paused_import.reload.completed_at).to eq(completed_at)
      expect(response).to redirect_to(data_source_uploads_path(data_source_id: data_source.id))
    end

    it 'returns not found and enqueues no second job when the import was already resumed' do
      expect do
        put hmis_csv_importer_importer_restart_path(paused_import)
        put hmis_csv_importer_importer_restart_path(paused_import)
      end.to have_enqueued_job(Importing::HudZip::ResumeHmisImportJob).exactly(:once)

      expect(response).to have_http_status(:not_found)
    end

    ['complete', 'importing'].each do |status|
      it "returns not found and changes nothing for an import with status #{status}" do
        importer_log = create(:hmis_csv_importer_log, data_source: data_source, status: status)
        import = import_for(importer_log)
        completed_at = import.reload.completed_at

        expect do
          put hmis_csv_importer_importer_restart_path(import)
        end.not_to have_enqueued_job(Importing::HudZip::ResumeHmisImportJob)

        expect(response).to have_http_status(:not_found)
        expect(importer_log.reload.status).to eq(status)
        expect(import.reload.completed_at).to eq(completed_at)
      end
    end

    it 'returns not found for a paused import in a data source the user cannot view' do
      other_log = create(:hmis_csv_importer_log, data_source: other_data_source, status: 'paused', completed_at: nil)
      other_import = import_for(other_log)

      expect do
        put hmis_csv_importer_importer_restart_path(other_import)
      end.not_to have_enqueued_job(Importing::HudZip::ResumeHmisImportJob)

      expect(response).to have_http_status(:not_found)
      expect(other_log.reload.status).to eq('paused')
    end

    context 'when a later import for the data source has completed' do
      let!(:later_log) { create(:hmis_csv_importer_log, data_source: data_source, status: 'complete') }

      it 'resumes the paused import' do
        expect do
          put hmis_csv_importer_importer_restart_path(paused_import)
        end.to have_enqueued_job(Importing::HudZip::ResumeHmisImportJob).with(import_id: paused_import.id)

        expect(paused_log.reload.status).to eq('resuming')
        expect(response).to redirect_to(data_source_uploads_path(data_source_id: data_source.id))
      end
    end

    context 'when the user can view imports but not upload HUD zips' do
      let(:role) { create(:role, can_view_imports: true) }

      it 'does not resume a paused import' do
        expect do
          put hmis_csv_importer_importer_restart_path(paused_import)
        end.not_to have_enqueued_job(Importing::HudZip::ResumeHmisImportJob)

        expect(paused_log.reload.status).to eq('paused')
        expect(response).to have_http_status(:redirect)
      end
    end

    context 'when the user can upload HUD zips only for another data source' do
      include_context 'when the user can upload HUD zips only for another data source'

      it 'returns not found and does not resume the import' do
        expect do
          put hmis_csv_importer_importer_restart_path(paused_import)
        end.not_to have_enqueued_job(Importing::HudZip::ResumeHmisImportJob)

        expect(response).to have_http_status(:not_found)
        expect(paused_log.reload.status).to eq('paused')
      end
    end
  end

  describe 'GET import log page' do
    let(:warning) { HmisCsvImporter::Importer::ImporterLog::LATER_IMPORT_RESUME_WARNING }

    def resume_link
      Nokogiri::HTML(response.body).at_css("a[href='#{hmis_csv_importer_importer_restart_path(paused_import)}']")
    end

    it 'shows the resume link without a warning to a user who can upload HUD zips' do
      get import_path(paused_import)

      expect(resume_link).not_to be_nil
      expect(resume_link['data-confirm']).to be_nil
      expect(Nokogiri::HTML(response.body).text).not_to include(warning)
    end

    context 'when a later import for the data source has completed' do
      let!(:later_log) { create(:hmis_csv_importer_log, data_source: data_source, status: 'complete') }

      it 'shows the resume link with the warning on the page and in its confirmation' do
        get import_path(paused_import)

        expect(response).to have_http_status(:ok)
        expect(resume_link['data-confirm']).to eq(warning)
        expect(Nokogiri::HTML(response.body).text).to include(warning)
      end
    end

    context 'when the user can view imports but not upload HUD zips' do
      let(:role) { create(:role, can_view_imports: true) }

      it 'hides the resume link' do
        get import_path(paused_import)

        expect(response).to have_http_status(:ok)
        expect(response.body).not_to include(hmis_csv_importer_importer_restart_path(paused_import))
      end
    end

    context 'when the user can upload HUD zips only for another data source' do
      include_context 'when the user can upload HUD zips only for another data source'

      it 'hides the resume link' do
        get import_path(paused_import)

        expect(response).to have_http_status(:ok)
        expect(response.body).not_to include(hmis_csv_importer_importer_restart_path(paused_import))
      end
    end
  end
end
