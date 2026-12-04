###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'

RSpec.describe NonHmisUploadsController, type: :request do
  include AccessControlSetup

  let(:data_source) { create(:source_data_source) }
  let(:other_data_source) { create(:source_data_source) }
  let(:role) { create(:role, can_upload_dashboard_extras: true) }
  let(:other_project) { create(:hud_project, data_source: other_data_source) }
  let(:pdf) { Rack::Test::UploadedFile.new(Rails.root.join('spec/fixtures/files/test.pdf'), 'application/pdf') }

  def create_upload(for_data_source, filename:, bytes:)
    upload = GrdaWarehouse::NonHmisUpload.new(data_source: for_data_source, percent_complete: 0.0, content_type: 'text/csv')
    upload.upload_file.attach(io: StringIO.new(bytes), filename: filename, content_type: 'text/csv')
    upload.save!
    upload
  end

  let!(:upload) { create_upload(data_source, filename: 'own_upload.csv', bytes: 'own,bytes') }
  let!(:other_upload) { create_upload(other_data_source, filename: 'other_upload.csv', bytes: 'other,secret') }

  shared_examples 'upload scoping' do
    describe 'GET new' do
      # The form partial called `f.hidden_field :file_cache`, a method CarrierWave used to
      # generate on mounted uploaders, so the page raised NoMethodError once CarrierWave was removed.
      it 'renders the upload form with a file input' do
        get new_data_source_non_hmis_upload_path(data_source)

        expect(response).to have_http_status(:ok)
        expect(response.body).to include('type="file"')
      end

      it 'returns 404 for a data source reached only through a project' do
        get new_data_source_non_hmis_upload_path(other_data_source)

        expect(response).to have_http_status(:not_found)
      end
    end

    describe 'GET index' do
      it 'lists only the uploads of the data source' do
        get data_source_non_hmis_uploads_path(data_source)

        expect(response).to have_http_status(:ok)
        expect(response.body).to include('own_upload.csv')
        expect(response.body).not_to include('other_upload.csv')
      end

      it 'returns 404 for a data source reached only through a project' do
        get data_source_non_hmis_uploads_path(other_data_source)

        expect(response).to have_http_status(:not_found)
      end
    end

    describe 'GET show' do
      it 'serves an upload that belongs to the data source in the URL' do
        get data_source_non_hmis_upload_path(data_source, upload)

        expect(response).to have_http_status(:ok)
        expect(response.body).to eq('own,bytes')
      end

      it 'returns 404 for another data source upload requested through this data source' do
        get data_source_non_hmis_upload_path(data_source, other_upload)

        expect(response).to have_http_status(:not_found)
        expect(response.headers['Content-Disposition']).to be_nil
      end

      it 'returns 404 for an upload on a data source reached only through a project' do
        get data_source_non_hmis_upload_path(other_data_source, other_upload)

        expect(response).to have_http_status(:not_found)
        expect(response.headers['Content-Disposition']).to be_nil
      end
    end

    describe 'POST create' do
      it 'attaches the uploaded file to ActiveStorage' do
        expect do
          post data_source_non_hmis_uploads_path(data_source), params: { grda_warehouse_non_hmis_upload: { file: pdf } }
        end.to change(GrdaWarehouse::NonHmisUpload, :count).by(1)

        expect(response).to redirect_to(data_source_non_hmis_uploads_path(data_source))
        created = GrdaWarehouse::NonHmisUpload.order(:id).last
        expect(created.data_source_id).to eq(data_source.id)
        expect(created.upload_file).to be_attached
      end

      it 'returns 404 and queues nothing for a data source reached only through a project' do
        expect do
          post data_source_non_hmis_uploads_path(other_data_source), params: { grda_warehouse_non_hmis_upload: { file: pdf } }
        end.to not_change(GrdaWarehouse::NonHmisUpload, :count).
          and not_change(Delayed::Job, :count)

        expect(response).to have_http_status(:not_found)
      end
    end
  end

  context 'with an ACL user' do
    let(:user) { create(:acl_user) }
    let(:upload_collection) { create(:collection) }
    let(:project_collection) { create(:collection) }
    let(:project_role) { create(:role, can_view_projects: true, can_upload_dashboard_extras: true) }

    before do
      upload_collection.set_viewables({ data_sources: [data_source.id] })
      setup_access_control(user, role, upload_collection)
      project_collection.set_viewables({ projects: [other_project.id] })
      setup_access_control(user, project_role, project_collection)
      sign_in user
    end

    include_examples 'upload scoping'
  end

  context 'with a legacy role user' do
    let(:user) { create(:user) }

    before do
      user.legacy_roles << role
      user.add_viewable(data_source)
      user.add_viewable(other_project)
      sign_in user
    end

    include_examples 'upload scoping'
  end

  context 'with a legacy user assigned the data source but without the upload permission' do
    let(:user) { create(:user) }
    let(:edit_role) { create(:role, can_view_projects: true, can_edit_data_sources: true) }

    before do
      user.legacy_roles << edit_role
      user.add_viewable(data_source)
      sign_in user
    end

    it 'does not serve the data source upload' do
      get data_source_non_hmis_upload_path(data_source, upload)

      expect(response).to have_http_status(:redirect).or have_http_status(:not_found)
      expect(response.headers['Content-Disposition']).to be_nil
    end

    it 'creates no upload and queues no job' do
      expect do
        post data_source_non_hmis_uploads_path(data_source), params: { grda_warehouse_non_hmis_upload: { file: pdf } }
      end.to not_change(GrdaWarehouse::NonHmisUpload, :count).
        and not_change(Delayed::Job, :count)

      expect(response).to have_http_status(:redirect).or have_http_status(:not_found)
    end
  end
end
