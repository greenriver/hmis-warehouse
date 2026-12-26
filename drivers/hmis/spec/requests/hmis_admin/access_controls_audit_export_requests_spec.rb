###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'

RSpec.describe DocumentExportsController, 'HMIS access controls audit export', type: :request do
  let(:export_type) { 'GrdaWarehouse::DocumentExports::HmisAccessControlsAuditExport' }
  let!(:data_source) { create(:hmis_data_source) }
  let(:hmis_admin) { create(:acl_user) }
  let(:other_hmis_admin) { create(:acl_user) }
  let(:audit_only_user) { create(:acl_user) }
  let(:non_admin_hmis_user) { create(:acl_user) }

  before do
    allow(HmisEnforcement).to receive(:hmis_enabled?).and_return(true)
    create_access_control(Hmis::User.find(hmis_admin.id), [], with_permission: :can_administer_hmis)
    create_access_control(Hmis::User.find(other_hmis_admin.id), [], with_permission: :can_administer_hmis)
    create_access_control(Hmis::User.find(non_admin_hmis_user.id), data_source, without_permission: :can_administer_hmis)
    setup_access_control(audit_only_user, create(:role, can_audit_users: true), create(:collection))
  end

  def completed_export_for(export_user)
    GrdaWarehouse::DocumentExports::HmisAccessControlsAuditExport.create!(
      user: export_user,
      status: DocumentExportBehavior::COMPLETED_STATUS,
      filename: 'hmis-access-controls.xlsx',
      mime_type: DocumentExportBehavior::EXCEL_MIME_TYPE,
      file_data: 'xlsx-bytes',
    )
  end

  def create_export
    post document_exports_path, params: { type: export_type, query_string: '' }
  end

  context 'when the user can administer HMIS' do
    before { sign_in hmis_admin }

    it 'creates and queues the export' do
      expect { create_export }.to change { hmis_admin.document_exports.where(type: export_type).count }.from(0).to(1)

      expect(DocumentExportJob).to have_been_enqueued.with(export_id: hmis_admin.document_exports.sole.id)
      expect(response).to have_http_status(:ok)
      expect(response.parsed_body['status']).to eq(GrdaWarehouse::DocumentExport::PENDING_STATUS)
    end

    it 'rebuilds a recent completed export instead of reusing it' do
      export = completed_export_for(hmis_admin)
      export.update!(query_string: '')

      expect { create_export }.to have_enqueued_job(DocumentExportJob).with(export_id: export.id)

      expect(response.parsed_body['status']).to eq(DocumentExportBehavior::PENDING_STATUS)
      expect(hmis_admin.document_exports.count).to eq(1)
    end

    it 'downloads a completed export' do
      export = completed_export_for(hmis_admin)

      get download_document_export_path(export)

      expect(response).to have_http_status(:ok)
      expect(response.body).to eq('xlsx-bytes')
    end

    it 'lets the owner poll and download a completed export' do
      export = completed_export_for(hmis_admin)

      get document_export_path(export)
      expect(response).to have_http_status(:ok)
      expect(response.parsed_body['status']).to eq(DocumentExportBehavior::COMPLETED_STATUS)

      get download_document_export_path(export)
      expect(response).to have_http_status(:ok)
      expect(response.body).to eq('xlsx-bytes')
    end

    it 'returns not found when polling another HMIS admin\'s export' do
      export = completed_export_for(other_hmis_admin)

      get document_export_path(export)

      expect(response).to have_http_status(:not_found)
    end

    it 'returns not found when downloading another HMIS admin\'s export' do
      export = completed_export_for(other_hmis_admin)

      get download_document_export_path(export)

      expect(response).to have_http_status(:not_found)
    end
  end

  context 'when the user cannot administer HMIS' do
    before { sign_in audit_only_user }

    it 'refuses to create the export for a user who can only audit users' do
      create_export

      expect(response).to redirect_to(audit_only_user.my_root_path)
      expect(audit_only_user.document_exports.count).to eq(0)
    end

    it 'refuses to download their own completed export' do
      export = completed_export_for(audit_only_user)

      get download_document_export_path(export)

      expect(response).to redirect_to(audit_only_user.my_root_path)
      expect(response.body).not_to include('xlsx-bytes')
    end
  end

  context 'when the user has every HMIS permission except administering HMIS' do
    before { sign_in non_admin_hmis_user }

    it 'refuses to create the export' do
      create_export

      expect(response).to redirect_to(non_admin_hmis_user.my_root_path)
      expect(non_admin_hmis_user.document_exports.count).to eq(0)
    end

    it 'refuses to download their own completed export' do
      export = completed_export_for(non_admin_hmis_user)

      get download_document_export_path(export)

      expect(response).to redirect_to(non_admin_hmis_user.my_root_path)
      expect(response.body).not_to include('xlsx-bytes')
    end
  end

  context 'when HMIS is disabled' do
    before do
      allow(HmisEnforcement).to receive(:hmis_enabled?).and_return(false)
      sign_in hmis_admin
    end

    it 'refuses to create the export' do
      create_export

      expect(response).to redirect_to(hmis_admin.my_root_path)
      expect(hmis_admin.document_exports.count).to eq(0)
    end

    it 'refuses to download a completed export' do
      export = completed_export_for(hmis_admin)

      get download_document_export_path(export)

      expect(response).to redirect_to(hmis_admin.my_root_path)
      expect(response.body).not_to include('xlsx-bytes')
    end
  end
end
