###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'
require_relative '../shared_contexts/hud_enrollment_builders'

RSpec.describe 'ProjectsController combine_enrollments', type: :request do
  include_context 'HUD enrollment builders'

  let(:extension) { 'HmisCsvImporter::Aggregated::CombineEnrollments' }
  let(:data_source) { create(:source_data_source) }
  let(:organization) { create(:hud_organization, data_source: data_source) }
  let!(:project) { create(:hud_project, data_source_id: data_source.id, OrganizationID: organization.OrganizationID, combine_enrollments: false, extrapolate_contacts: false) }
  let(:user) { create(:acl_user) }
  let(:config_role) { create(:role, can_view_projects: true, can_edit_projects: true, can_edit_data_sources: true, can_manage_config: true) }
  let(:editor_role) { create(:role, can_view_projects: true, can_edit_projects: true) }

  def grant(role, viewables)
    collection = create(:collection)
    collection.set_viewables(viewables)
    setup_access_control(user, role, collection)
  end

  def patch_project(params)
    patch project_path(project), params: { project: params }
  end

  before do
    Collection.maintain_system_groups
  end

  context 'with config rights and data source access' do
    before do
      grant(config_role, { projects: [project.id], data_sources: [data_source.id] })
      sign_in user
    end

    it 'turns on aggregation for a config admin with data source access' do
      PaperTrailHelper.with_paper_trail { patch_project(combine_enrollments: '1') }

      expect(project.reload.combine_enrollments).to eq(true)
      expect(data_source.reload.import_aggregators['Enrollment']).to include(extension)
      version = project.versions.last
      expect(version.whodunnit).to eq(user.id.to_s)
      expect(version.changeset).to have_key('combine_enrollments')
    end

    it 'leaves seeding of aggregate tables to the next import' do
      client = create_client_with_warehouse_link(first_name: 'Seed', last_name: 'Check')
      create_enrollment(client: client, project: project, entry_date: 2.months.ago.to_date)

      patch_project(combine_enrollments: '1')

      expect(project.enrollments.count).to eq(1)
      expect(HmisCsvImporter::Aggregated::Enrollment.where(data_source_id: data_source.id, ProjectID: project.ProjectID)).to be_empty
    end

    it 'turning it off keeps the data source extension' do
      project.convert_to_aggregated!

      patch_project(combine_enrollments: '0')

      expect(project.reload.combine_enrollments).to eq(false)
      expect(data_source.reload.import_aggregators['Enrollment']).to include(extension)
    end

    it 'enables combining for a project in an HMIS data source' do
      data_source.update_column(:hmis, 'hmis.example.test')

      patch_project(combine_enrollments: '1')

      expect(project.reload.combine_enrollments).to eq(true)
      expect(data_source.reload.import_aggregators['Enrollment']).to include(extension)
    end

    it 'shows the checkbox on the edit page' do
      get edit_project_path(project)

      expect(response.body).to include('project[combine_enrollments]')
    end

    it 'adds the migration-only hint to the checkbox for an HMIS data source' do
      get edit_project_path(project)
      expect(response.body).not_to include('only while migrating data into it')

      data_source.update_column(:hmis, 'hmis.example.test')
      get edit_project_path(project)
      expect(response.body).to include('only while migrating data into it')
    end

    it 'warns on the show page when the data source extension is off' do
      project.update!(combine_enrollments: true)
      data_source.update!(import_aggregators: {})

      get project_path(project)

      expect(response.body).to include('Enrollments are not being combined')
      expect(response.body).to include(edit_hmis_csv_importer_importer_extension_path(data_source.id))
    end

    it 'does not warn on the show page when the data source extension is on' do
      project.convert_to_aggregated!

      get project_path(project)

      expect(response.body).not_to include('Enrollments are not being combined')
    end
  end

  context 'with project edit rights but not config rights' do
    before do
      grant(editor_role, { projects: [project.id], data_sources: [data_source.id] })
      sign_in user
    end

    it 'ignores the flag from a user who can edit projects but not manage config' do
      patch_project(combine_enrollments: '1', extrapolate_contacts: '1')

      expect(project.reload.combine_enrollments).to eq(false)
      expect(project.extrapolate_contacts).to eq(true)
    end

    it 'keeps the flag on when a user who can edit projects but not manage config submits it off' do
      project.update!(combine_enrollments: true)

      patch_project(combine_enrollments: '0', extrapolate_contacts: '1')

      expect(project.reload.combine_enrollments).to eq(true)
      expect(project.extrapolate_contacts).to eq(true)
    end

    it 'shows the checkbox only to users allowed to set it' do
      get edit_project_path(project)

      expect(response.body).to include('project[extrapolate_contacts]')
      expect(response.body).not_to include('project[combine_enrollments]')
    end
  end

  context 'with config rights but no access to the data source' do
    let(:other_data_source) { create(:source_data_source) }

    before do
      grant(config_role, { projects: [project.id], data_sources: [other_data_source.id] })
      sign_in user
    end

    it 'ignores the flag from a config admin without access to the data source' do
      patch_project(combine_enrollments: '1', extrapolate_contacts: '1')

      expect(project.reload.combine_enrollments).to eq(false)
      expect(project.extrapolate_contacts).to eq(true)
    end
  end
end
