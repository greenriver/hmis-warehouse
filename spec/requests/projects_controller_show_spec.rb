###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'
require_relative '../shared_contexts/hud_enrollment_builders'

RSpec.describe 'ProjectsController#show', type: :request do
  include_context 'HUD enrollment builders'

  let!(:user) { create(:acl_user) }
  let!(:collection) { create(:collection) }
  let!(:role) { create(:role, can_view_projects: true, can_view_client_name: true, can_view_clients: true, can_upload_hud_zips: true) }
  let!(:project) { create_project(project_type: 1) }

  before do
    Collection.maintain_system_groups
    collection.set_viewables({ projects: [project.id] })
    setup_access_control(user, role, collection)
    sign_in user
  end

  def build_preload_client(index)
    source = create_client_with_warehouse_link(first_name: "Preload#{index}", last_name: 'Coverage')
    create_enrollment(client: source, project: project, entry_date: 2.months.ago.to_date)
    source.destination_client
  end

  it 'lists every enrolled client when more clients than the preload miss threshold are enrolled' do
    extra = Array.new(preload_miss_client_count) { |i| build_preload_client(i) }
    GrdaWarehouse::Tasks::ServiceHistory::Enrollment.find_each(&:rebuild_service_history!)

    get project_path(project)

    expect(response).to have_http_status(:ok)
    extra.each { |client| expect(response.body).to include(client.FirstName) }
  end

  describe 'a confidential project with an enrolled client' do
    let(:client_name) { 'Wilhelmina Okafor' }
    let(:confidential_names_role) do
      create(:role, can_view_projects: true, can_view_confidential_project_names: true)
    end

    before do
      source = create_client_with_warehouse_link(first_name: 'Wilhelmina', last_name: 'Okafor')
      create_enrollment(client: source, project: project, entry_date: 2.months.ago.to_date)
      GrdaWarehouse::Tasks::ServiceHistory::Enrollment.find_each(&:rebuild_service_history!)
      project.update!(confidential: true)
    end

    def expect_client_name_shown
      get project_path(project)

      expect(response).to have_http_status(:ok)
      expect(response.body).to include(client_name)
      expect(response.body).not_to include('Confidential Client')
    end

    def expect_client_name_hidden
      get project_path(project)

      expect(response).to have_http_status(:ok)
      expect(response.body).not_to include(client_name)
      expect(response.body).to include('Confidential Client')
    end

    context 'with an ACL user' do
      it 'hides the client name without permission on the project' do
        expect_client_name_hidden
      end

      it 'shows the client name with can_view_confidential_project_names on the project' do
        grant_project_access(user, confidential_names_role, [project], mode: :acl)

        expect_client_name_shown
      end

      it 'shows the client name with can_edit_projects on the project' do
        edit_role = create(:role, can_view_projects: true, can_edit_projects: true)
        grant_project_access(user, edit_role, [project], mode: :acl)

        expect_client_name_shown
      end

      it 'hides the client name with can_edit_projects on a different project only' do
        other_project = create_project(project_type: 1)
        edit_role = create(:role, can_view_projects: true, can_edit_projects: true)
        grant_project_access(user, edit_role, [other_project], mode: :acl)

        expect_client_name_hidden
      end
    end

    context 'with a legacy user' do
      let!(:user) { create(:user) }
      let(:legacy_permissions) do
        {
          can_view_projects: true,
          can_view_client_name: true,
          can_view_clients: true,
          can_upload_hud_zips: true,
        }
      end

      it 'hides the client name without can_view_confidential_project_names' do
        grant_project_access(user, create(:role, **legacy_permissions), [project], mode: :legacy)

        expect_client_name_hidden
      end

      it 'shows the client name with can_view_confidential_project_names' do
        legacy_role = create(:role, **legacy_permissions, can_view_confidential_project_names: true)
        grant_project_access(user, legacy_role, [project], mode: :legacy)

        expect_client_name_shown
      end
    end
  end
end
