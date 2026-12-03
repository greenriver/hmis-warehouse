###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'

RSpec.describe DataSourcesController, type: :request do
  include AccessControlSetup

  let(:data_source) { create(:source_data_source) }
  let(:other_data_source) { create(:source_data_source) }
  let(:user) { create(:acl_user) }
  let(:edit_role) { create(:role, can_view_projects: true, can_edit_data_sources: true) }
  let(:upload_role) { create(:role, can_upload_dashboard_extras: true) }
  let(:upload_link) { new_data_source_non_hmis_upload_path(data_source) }

  before do
    edit_collection = create(:collection)
    edit_collection.set_viewables({ data_sources: [data_source.id] })
    setup_access_control(user, edit_role, edit_collection)
    sign_in user
  end

  describe 'GET show, upload link in the More menu' do
    it 'is present when the upload role covers the data source' do
      upload_collection = create(:collection)
      upload_collection.set_viewables({ data_sources: [data_source.id] })
      setup_access_control(user, upload_role, upload_collection)

      get data_source_path(data_source)

      expect(response).to have_http_status(:ok)
      expect(response.body).to include(%(href="#{upload_link}"))
    end

    it 'is absent when the upload role covers a different data source' do
      upload_collection = create(:collection)
      upload_collection.set_viewables({ data_sources: [other_data_source.id] })
      setup_access_control(user, upload_role, upload_collection)

      get data_source_path(data_source)

      expect(response).to have_http_status(:ok)
      expect(response.body).to include('External HMIS Configuration')
      expect(response.body).not_to include(%(href="#{upload_link}"))
    end
  end

  describe 'GET show, upload link for a legacy user' do
    let(:legacy_user) { create(:user) }
    let(:legacy_edit_role) { create(:role, can_view_projects: true, can_edit_data_sources: true) }
    let(:legacy_roles) { [legacy_edit_role] }

    before do
      legacy_roles.each { |legacy_role| legacy_user.legacy_roles << legacy_role }
      legacy_user.add_viewable(data_source)
      sign_in legacy_user
    end

    it 'is absent without the upload permission' do
      get data_source_path(data_source)

      expect(response).to have_http_status(:ok)
      expect(response.body).to include('External HMIS Configuration')
      expect(response.body).not_to include(%(href="#{upload_link}"))
    end

    context 'with the upload permission' do
      let(:legacy_roles) { [legacy_edit_role, upload_role] }

      it 'is present' do
        get data_source_path(data_source)

        expect(response).to have_http_status(:ok)
        expect(response.body).to include(%(href="#{upload_link}"))
      end
    end
  end
end
