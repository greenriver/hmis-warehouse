###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'

RSpec.describe MaYyaReport::Filter, type: :model do
  let(:placeholder) { GrdaWarehouse::Hud::Project.confidential_project_name }

  let(:data_source) { create(:grda_warehouse_data_source) }
  let(:other_data_source) { create(:grda_warehouse_data_source) }
  let(:org1) { create(:hud_organization, data_source: data_source) }
  let(:org2) { create(:hud_organization, data_source: data_source) }
  let(:confidential_org) { create(:hud_organization, data_source: data_source, confidential: true) }

  let!(:project_a) { create(:hud_project, data_source: data_source, OrganizationID: org1.OrganizationID) }
  let!(:project_b) { create(:hud_project, data_source: data_source, OrganizationID: org1.OrganizationID) }
  let!(:project_c) { create(:hud_project, data_source: data_source, OrganizationID: org2.OrganizationID) }
  let!(:project_d) { create(:hud_project, data_source: data_source, OrganizationID: org1.OrganizationID, confidential: true) }
  let!(:project_e) { create(:hud_project, data_source: data_source, OrganizationID: org1.OrganizationID, confidential: true) }
  let!(:project_g) { create(:hud_project, data_source: data_source, OrganizationID: confidential_org.OrganizationID) }
  let!(:unviewable_project) { create(:hud_project, data_source: other_data_source, OrganizationID: org1.OrganizationID) }

  let(:runner_role) do
    create(
      :role,
      name: 'Runner',
      can_view_assigned_reports: true,
      can_view_projects: true,
      can_view_project_related_filters: true,
      can_report_on_confidential_projects: true,
      can_view_confidential_project_names: true,
    )
  end
  let(:viewer_role) { create(:role, name: 'Viewer', can_view_assigned_reports: true, can_view_projects: true) }
  let(:names_role) { create(:role, name: 'Namer', can_view_projects: true, can_view_confidential_project_names: true) }

  let(:runner) { create(:acl_user) }
  let(:viewer) { create(:acl_user) }

  before do
    create(:lookup_coc, coc_code: 'XX-500')
    create(:lookup_coc, coc_code: 'XX-501', official_name: 'Fake CoC 501')
    [project_a, project_b, project_d, project_e, project_g].each do |project|
      create(:hud_project_coc, ProjectID: project.ProjectID, data_source_id: data_source.id, CoCCode: 'XX-500')
    end
    create(:hud_project_coc, ProjectID: project_c.ProjectID, data_source_id: data_source.id, CoCCode: 'XX-501')

    collection = create(:collection)
    collection.set_viewables({ data_sources: [data_source.id] })
    setup_access_control(runner, runner_role, collection)
    setup_access_control(viewer, viewer_role, collection)
  end

  def build_filter(**options)
    described_class.new(user_id: runner.id, enforce_one_year_range: false).update(options)
  end

  describe '#chosen_projects' do
    it 'lists only the chosen project when a CoC it belongs to is also chosen' do
      filter = build_filter(project_ids: [project_a.id], coc_codes: ['XX-500'])

      expect(filter.chosen_projects).to contain_exactly(project_a.name(runner))
    end

    it 'lists nothing when the chosen project is outside the chosen CoC' do
      filter = build_filter(project_ids: [project_c.id], coc_codes: ['XX-500'])

      expect(filter.chosen_projects).to eq([])
    end

    it 'lists the projects of a chosen organization, masking a confidential one for the viewer' do
      filter = build_filter(organization_ids: [org1.id])
      filter.viewer = viewer

      expect(filter.chosen_projects).to contain_exactly(project_a.name, project_b.name, placeholder, placeholder)
    end

    it 'lists the projects in a chosen CoC and leaves out projects in other CoCs' do
      filter = build_filter(coc_codes: ['XX-500'])
      filter.viewer = viewer

      expect(filter.chosen_projects).to contain_exactly(
        project_a.name, project_b.name, placeholder, placeholder, placeholder
      )
    end

    it 'lists nothing when the chosen project is not in the chosen organization' do
      filter = build_filter(project_ids: [project_a.id], organization_ids: [org2.id])

      expect(filter.chosen_projects).to eq([])
    end

    it 'lists projects in the chosen data source and not those outside the runner access' do
      filter = build_filter(data_source_ids: [data_source.id, other_data_source.id])
      filter.viewer = viewer

      expect(filter.chosen_projects).to contain_exactly(
        project_a.name, project_b.name, project_c.name, placeholder, placeholder, placeholder
      )
    end

    it 'does not list a chosen project the runner cannot view' do
      filter = build_filter(project_ids: [project_a.id, unviewable_project.id])

      expect(filter.chosen_projects).to contain_exactly(project_a.name)
    end

    it 'unions chosen projects with the projects of chosen project groups' do
      group = create(:project_group)
      group.projects = [project_b]
      filter = build_filter(project_ids: [project_a.id], project_group_ids: [group.id])

      expect(filter.chosen_projects).to contain_exactly(project_a.name, project_b.name)
    end

    it 'returns nil when no project, group, organization, data source, or CoC is chosen' do
      filter = build_filter

      expect(filter.chosen_projects).to be_nil
      expect(filter.describe_filter_as_html([:project_ids])).not_to include('Projects')
    end

    it 'shows the runner the real name of a confidential project when no viewer is set' do
      filter = build_filter(project_ids: [project_d.id])

      expect(filter.chosen_projects).to contain_exactly(project_d.ProjectName)
    end

    it 'masks a confidential project for a viewer without name permission' do
      filter = build_filter(project_ids: [project_d.id])
      filter.viewer = viewer

      expect(filter.chosen_projects).to contain_exactly(placeholder)
    end

    it 'shows the real name only for confidential projects the viewer is granted' do
      granted = create(:collection)
      granted.set_viewables({ projects: [project_e.id] })
      setup_access_control(viewer, names_role, granted)
      filter = build_filter(project_ids: [project_d.id, project_e.id])
      filter.viewer = viewer

      expect(filter.chosen_projects).to contain_exactly(project_e.ProjectName, placeholder)
    end

    it 'masks a project in a confidential organization for the viewer' do
      filter = build_filter(project_ids: [project_g.id])
      filter.viewer = viewer

      expect(filter.chosen_projects).to contain_exactly(placeholder)
    end
  end
end
