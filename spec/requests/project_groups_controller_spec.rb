###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'

RSpec.describe ProjectGroupsController, type: :request do
  include AccessControlSetup

  let!(:user) { create(:user) }
  let!(:project_group) { create(:project_group, name: 'Test Group') }
  let!(:project_group_2) { create(:project_group, name: 'Another Group') }
  let!(:role) { create(:role, can_edit_project_groups: true, can_view_projects: true) }
  let!(:data_source) { create(:grda_warehouse_data_source) }
  let!(:organization1) { create(:hud_organization, data_source: data_source) }
  let!(:organization2) { create(:hud_organization, data_source: data_source) }

  let!(:project1) { create(:hud_project, project_name: 'Project 1', data_source: data_source, OrganizationID: organization1.OrganizationID, ProjectType: 1) }
  let!(:project2) { create(:hud_project, project_name: 'Project 2', data_source: data_source, OrganizationID: organization1.OrganizationID, ProjectType: 2) }
  let!(:project3) { create(:hud_project, project_name: 'Project 3', data_source: data_source, OrganizationID: organization2.OrganizationID, ProjectType: 1) }
  let!(:project4) { create(:hud_project, project_name: 'Project 4', data_source: data_source, OrganizationID: organization2.OrganizationID, ProjectType: 3) }

  before(:each) do
    user.legacy_roles << role
    # the form only saves projects, organizations, and data sources the editor can see
    user.access_group.add_viewable(data_source)
    user.clear_memery_cache!
    sign_in user
  end

  def listed_selections
    get project_groups_path
    selections = Nokogiri::HTML(response.body).css('td.reports .report-parameters__parameter')
    selections.to_h { |selection| selection.css('label').map { |label| label.text.strip } }
  end

  def downloaded_row
    get download_project_groups_path(format: :xlsx)
    sheet = Roo::Excelx.new(StringIO.new(response.body)).sheet(0)
    (2..sheet.last_row).map { |i| sheet.row(1).zip(sheet.row(i)).to_h }.find { |row| row['Name'] == project_group.name }
  end

  describe 'GET #index' do
    it 'lists project groups' do
      get project_groups_path
      expect(response).to have_http_status(:success)
      expect(assigns(:project_groups)).to include(project_group, project_group_2)
    end

    it 'filters project groups by search term' do
      get project_groups_path, params: { q: 'Test' }
      expect(response).to have_http_status(:success)
      expect(assigns(:project_groups)).to include(project_group)
      expect(assigns(:project_groups)).not_to include(project_group_2)
    end

    it 'displays notes in the response' do
      create(:project_group, name: 'Notes Group', notes: 'Visible note text')
      get project_groups_path
      expect(response.body).to include('Visible note text')
    end
  end

  describe 'POST #create' do
    context 'with inclusion and exclusion criteria' do
      let(:form_params) do
        {
          filters: { # expectation that we end up with only projects 1 and 3
            name: 'Test Project Group',
            notes: 'Some notes',
            project_ids: [project1.id, project2.id, project3.id].map(&:to_s),
            organization_ids: [organization1.id].map(&:to_s), # projects 1 and 2
            project_type_numbers: ['1', '2'], # projects 1, 2, and 3
            data_source_ids: [],
            excluded_project_ids: [project2.id].map(&:to_s), # project 2
            excluded_project_type_numbers: ['2'], # project 2
            users: [],
            editor_ids: [user.id],
          },
        }
      end

      it 'creates a project group with correct inclusion and exclusion criteria' do
        expect do
          post project_groups_path, params: form_params
        end.to change(GrdaWarehouse::ProjectGroup, :count).by(1)

        project_group = GrdaWarehouse::ProjectGroup.last

        # Test that the basic attributes are saved
        expect(project_group.name).to eq('Test Project Group')
        expect(project_group.notes).to eq('Some notes')

        # Test inclusion criteria are saved in the filter
        expect(project_group.filter.project_ids).to match_array([project1.id, project2.id, project3.id])
        expect(project_group.filter.organization_ids).to match_array([organization1.id])
        expect(project_group.filter.project_type_numbers).to match_array([1, 2])

        # Test exclusion criteria are saved in the filter
        expect(project_group.filter.excluded_project_ids).to match_array([project2.id])
        expect(project_group.filter.excluded_project_type_numbers).to match_array([2])

        # Test that maintain_projects! was called and projects are properly associated
        expected_project_ids = [project1.id, project3.id]
        expect(project_group.projects.pluck(:id)).to match_array(expected_project_ids)
      end
    end
  end

  describe 'PATCH #update' do
    let!(:project_group) { create(:project_group, name: 'Original Name') }
    let!(:project_group_id) { project_group.id }

    context 'updating inclusion and exclusion criteria' do
      let(:update_params) do
        {
          filters: {
            name: 'Updated Project Group', # expectation that we end up with only project 4
            notes: 'Updated notes',
            project_ids: [project1.id, project4.id].map(&:to_s), # projects 1 and 4
            organization_ids: [organization2.id].map(&:to_s), # projects 3 and 4
            project_type_numbers: ['3'], # project 4
            data_source_ids: [],
            excluded_project_ids: [project2.id].map(&:to_s), # project 2
            excluded_project_type_numbers: ['1'], # projects 1 and 3
            users: [],
            editor_ids: [user.id],
          },
        }
      end

      it 'updates the project group with new inclusion and exclusion criteria' do
        patch project_group_path(project_group), params: update_params

        project_group = GrdaWarehouse::ProjectGroup.find(project_group_id)

        # Test that basic attributes are updated
        expect(project_group.name).to eq('Updated Project Group')
        expect(project_group.notes).to eq('Updated notes')

        # Test inclusion criteria are updated in the filter
        expect(project_group.filter.project_ids).to match_array([project1.id, project4.id])
        expect(project_group.filter.organization_ids).to match_array([organization2.id])
        expect(project_group.filter.project_type_numbers).to match_array([3])

        # Test exclusion criteria are updated in the filter
        expect(project_group.filter.excluded_project_ids).to match_array([project2.id])
        expect(project_group.filter.excluded_project_type_numbers).to match_array([1])

        # Test that maintain_projects! was called and projects are properly associated
        expected_project_ids = [project4.id]
        expect(project_group.projects.pluck(:id)).to match_array(expected_project_ids)
      end
    end
  end

  describe 'deleting project groups' do
    it "DELETE #destroy removes the project group's system collection" do
      collection = project_group.editable_access_control.collection # project groups support editable only

      delete project_group_path(project_group)

      expect(response).to redirect_to(project_groups_path)
      expect(GrdaWarehouse::ProjectGroup.find_by(id: project_group.id)).to be_nil
      expect(Collection.find_by(id: collection.id)).to be_nil
    end

    it "delete_multiple removes each project group's system collection" do
      collection_1 = project_group.editable_access_control.collection
      collection_2 = project_group_2.editable_access_control.collection

      post delete_multiple_project_groups_path, params: { selections: { group: [project_group.id.to_s, project_group_2.id.to_s] } }

      expect(response).to redirect_to(project_groups_path)
      expect(GrdaWarehouse::ProjectGroup.find_by(id: project_group.id)).to be_nil
      expect(GrdaWarehouse::ProjectGroup.find_by(id: project_group_2.id)).to be_nil
      expect(Collection.find_by(id: collection_1.id)).to be_nil
      expect(Collection.find_by(id: collection_2.id)).to be_nil
    end

    it 'delete_multiple does not delete project groups that were not selected' do
      selected_collection = project_group.editable_access_control.collection
      unselected = create(:project_group, name: 'Keep Me')
      unselected_collection = unselected.editable_access_control.collection

      post delete_multiple_project_groups_path, params: { selections: { group: [project_group.id.to_s] } }

      # selected group is torn down...
      expect(GrdaWarehouse::ProjectGroup.find_by(id: project_group.id)).to be_nil
      expect(Collection.find_by(id: selected_collection.id)).to be_nil
      # ...but an unselected group and its collection survive
      expect(GrdaWarehouse::ProjectGroup.find_by(id: unselected.id)).to be_present
      expect(Collection.find_by(id: unselected_collection.id)).to be_present
    end

    it 'delete_multiple with no selection redirects without deleting anything' do
      collection = project_group.editable_access_control.collection

      post delete_multiple_project_groups_path

      expect(response).to redirect_to(project_groups_path)
      expect(GrdaWarehouse::ProjectGroup.find_by(id: project_group.id)).to be_present
      expect(Collection.find_by(id: collection.id)).to be_present
    end
  end

  describe 'integration with project filtering' do
    let!(:project_group) { create(:project_group, skip_maintain_system_group: true) }

    it 'confirms that inclusion criteria adds projects and exclusion criteria removes them' do
      # Set up initial state with some included projects
      project_group.update(
        options: project_group.filter.update(
          {
            project_ids: [project1.id, project2.id, project3.id],
            excluded_project_ids: [],
          },
        ).to_h,
      )
      project_group.maintain_projects!

      expect(project_group.projects.count).to eq(3)

      # Now add exclusion criteria
      project_group.update(
        options: project_group.filter.update(
          {
            excluded_project_ids: [project2.id],
          },
        ).to_h,
      )
      project_group.maintain_projects!

      # Should now have 2 projects (project2 excluded)
      expect(project_group.projects.count).to eq(2)
      expect(project_group.projects.pluck(:id)).to match_array([project1.id, project3.id])
    end
  end

  describe 'delete guard' do
    let!(:collection) { project_group.editable_access_control.collection }

    shared_examples 'a group that cannot be deleted' do
      it 'DELETE #destroy leaves the group in place' do
        delete project_group_path(project_group)

        expect(response).to redirect_to(edit_project_group_path(project_group))
        expect(flash[:error]).to include(project_group.name)
        expect(GrdaWarehouse::ProjectGroup.find_by(id: project_group.id)).to be_present
        expect(Collection.find_by(id: collection.id)).to be_present
      end

      it 'delete_multiple skips the group, deletes the others, and flashes the skipped name' do
        post delete_multiple_project_groups_path, params: { selections: { group: [project_group.id.to_s, project_group_2.id.to_s] } }

        expect(response).to redirect_to(project_groups_path)
        expect(flash[:error]).to include(project_group.name)
        expect(flash[:error]).not_to include(project_group_2.name)
        expect(GrdaWarehouse::ProjectGroup.find_by(id: project_group.id)).to be_present
        expect(Collection.find_by(id: collection.id)).to be_present
        expect(GrdaWarehouse::ProjectGroup.find_by(id: project_group_2.id)).to be_nil
      end
    end

    context 'when the group populates a cohort' do
      before { create(:cohort, project_group_id: project_group.id) }

      it_behaves_like 'a group that cannot be deleted'
    end

    context 'when the group is used for CAS sync' do
      before do
        GrdaWarehouse::Config.first_or_create.update!(
          cas_available_method: 'project_group',
          cas_sync_project_group_id: project_group.id,
        )
      end

      after { GrdaWarehouse::Config.invalidate_cache }

      it_behaves_like 'a group that cannot be deleted'
    end
  end

  describe 'restricted editors' do
    let!(:other_data_source) { create(:grda_warehouse_data_source, short_name: 'HiddenSourceDS') }
    let!(:visible_organization) { create(:hud_organization, data_source: data_source, OrganizationName: 'Visible Org') }
    let!(:hidden_organization) { create(:hud_organization, data_source: other_data_source, OrganizationName: 'Hidden Org XYZ') }
    let!(:visible_project) do
      create(:hud_project, ProjectName: 'Visible Project ABC', data_source: data_source, OrganizationID: visible_organization.OrganizationID, ProjectType: 1)
    end
    let!(:confidential_project) do
      create(:hud_project, ProjectName: 'Secret Shelter QRS', confidential: true, data_source: data_source, OrganizationID: visible_organization.OrganizationID, ProjectType: 1)
    end
    let!(:hidden_project) do
      create(:hud_project, ProjectName: 'Out Of Scope Project DEF', data_source: other_data_source, OrganizationID: hidden_organization.OrganizationID, ProjectType: 1)
    end
    let!(:excluded_hidden_project) do
      create(:hud_project, ProjectName: 'Excluded Hidden GHI', data_source: other_data_source, OrganizationID: hidden_organization.OrganizationID, ProjectType: 1)
    end
    let!(:assigned_group) do
      group = create(:project_group, name: 'Assigned Group')
      group.update!(
        options: group.filter.update(
          project_ids: [visible_project.id, confidential_project.id, hidden_project.id],
          organization_ids: [hidden_organization.id],
          data_source_ids: [other_data_source.id],
          excluded_project_ids: [excluded_hidden_project.id],
        ).to_h,
      )
      group.maintain_projects!
      group
    end

    it 'the group includes all three projects regardless of who views it' do
      expect(assigned_group.projects).to contain_exactly(visible_project, confidential_project, hidden_project)
    end

    shared_examples 'a restricted editor' do
      it 'returns 404 on edit for an unassigned group' do
        get edit_project_group_path(project_group_2)
        expect(response).to have_http_status(:not_found)
      end

      it 'returns 404 on update for an unassigned group and leaves it unchanged' do
        patch project_group_path(project_group_2), params: { filters: { name: 'Hijacked', notes: 'x', project_ids: [], editor_ids: [], users: [] } }

        expect(response).to have_http_status(:not_found)
        expect(project_group_2.reload.name).to eq('Another Group')
      end

      it 'returns 404 on destroy for an unassigned group and leaves it in place' do
        delete project_group_path(project_group_2)

        expect(response).to have_http_status(:not_found)
        expect(GrdaWarehouse::ProjectGroup.find_by(id: project_group_2.id)).to be_present
      end

      it 'returns 404 on delete_multiple with an unassigned group and deletes neither group' do
        assigned_collection = assigned_group.editable_access_control.collection
        unassigned_collection = project_group_2.editable_access_control.collection
        # assigned group first, so it is destroyed before the unassigned lookup fails
        selected_ids = [assigned_group.id, project_group_2.id].map(&:to_s)

        post delete_multiple_project_groups_path, params: { selections: { group: selected_ids } }

        expect(response).to have_http_status(:not_found)
        expect(GrdaWarehouse::ProjectGroup.find_by(id: assigned_group.id)).to be_present
        expect(GrdaWarehouse::ProjectGroup.find_by(id: project_group_2.id)).to be_present
        expect(Collection.find_by(id: assigned_collection.id)).to be_present
        expect(Collection.find_by(id: unassigned_collection.id)).to be_present
      end

      it 'can open the assigned group' do
        get edit_project_group_path(assigned_group)
        expect(response).to have_http_status(:ok)
      end

      context 'when submitting selections the editor cannot see' do
        let(:submitted_filters) do
          {
            notes: '',
            project_ids: [visible_project.id, confidential_project.id, hidden_project.id].map(&:to_s),
            organization_ids: [hidden_organization.id].map(&:to_s),
            data_source_ids: [other_data_source.id].map(&:to_s),
            excluded_project_ids: [excluded_hidden_project.id].map(&:to_s),
            project_group_ids: [project_group_2.id].map(&:to_s),
            users: ['', *assigned_group.access_group_ids.map(&:to_s)],
            editor_ids: [restricted_user.id.to_s],
          }
        end

        def expect_only_viewable_selections(group, excluded_project_ids: [])
          filter = group.filter
          expect(filter.project_ids).to contain_exactly(visible_project.id)
          expect(filter.organization_ids).to be_empty
          expect(filter.data_source_ids).to be_empty
          expect(filter.excluded_project_ids).to match_array(excluded_project_ids)
          expect(filter.project_group_ids).to be_empty
          expect(group.projects).to contain_exactly(visible_project)
        end

        it 'drops them on update, keeping the saved exclusion of a project the editor cannot see' do
          patch project_group_path(assigned_group), params: { filters: submitted_filters.merge(name: 'Assigned Group') }

          expect(response).to redirect_to(edit_project_group_path(assigned_group))
          expect_only_viewable_selections(assigned_group.reload, excluded_project_ids: [excluded_hidden_project.id])
        end

        it 'keeps the saved exclusion of a project the editor cannot see when the form omits it' do
          patch project_group_path(assigned_group), params: { filters: submitted_filters.merge(name: 'Assigned Group', excluded_project_ids: ['']) }

          expect(assigned_group.reload.filter.excluded_project_ids).to contain_exactly(excluded_hidden_project.id)
        end

        it 'drops them on create' do
          expect do
            post project_groups_path, params: { filters: submitted_filters.merge(name: 'New Restricted Group') }
          end.to change(GrdaWarehouse::ProjectGroup, :count).by(1)

          expect_only_viewable_selections(GrdaWarehouse::ProjectGroup.find_by!(name: 'New Restricted Group'))
        end
      end

      context 'when submitting CoC codes' do
        before do
          { visible_project => 'XX-500', hidden_project => 'XX-501' }.each do |project, code|
            create(:hud_project_coc, data_source_id: project.data_source_id, ProjectID: project.ProjectID, CoCCode: code)
          end
        end

        def coc_filters(**overrides)
          { filters: { notes: '', included_coc_codes: ['XX-500', 'XX-501'], excluded_coc_codes: [''], users: [''], editor_ids: [restricted_user.id.to_s] }.merge(overrides) }
        end

        it 'drops an included CoC the editor is not offered and keeps a saved exclusion' do
          assigned_group.update!(options: assigned_group.options.merge('excluded_coc_codes' => ['XX-501']))

          patch project_group_path(assigned_group), params: coc_filters(name: 'Assigned Group')

          group = GrdaWarehouse::ProjectGroup.find(assigned_group.id)
          expect(group.included_coc_codes).to eq(['XX-500'])
          expect(group.excluded_coc_codes).to eq(['XX-501'])
          expect(group.projects).to contain_exactly(visible_project)
        end

        it 'drops a submitted exclusion the editor is not offered' do
          patch project_group_path(assigned_group), params: coc_filters(name: 'Assigned Group', excluded_coc_codes: ['XX-501'])

          expect(GrdaWarehouse::ProjectGroup.find(assigned_group.id).excluded_coc_codes).to be_empty
        end

        it 'does not warn about a hidden project that an included CoC keeps in the group' do
          create(:hud_project_coc, data_source_id: hidden_project.data_source_id, ProjectID: hidden_project.ProjectID, CoCCode: 'XX-500')
          assigned_group.update!(options: { included_coc_codes: ['XX-500'] })
          assigned_group.maintain_projects!
          expect(assigned_group.projects).to contain_exactly(visible_project, hidden_project)

          get edit_project_group_path(assigned_group)
          expect(response.body).not_to include('There Are Projects in This Project Group That You Cannot Access')

          patch project_group_path(assigned_group), params: coc_filters(name: 'Assigned Group', included_coc_codes: ['XX-500'])
          group = GrdaWarehouse::ProjectGroup.find(assigned_group.id)
          expect(group.projects).to contain_exactly(visible_project, hidden_project)
        end

        it 'does not warn about a hidden project that a project type keeps in the group' do
          assigned_group.update!(options: { project_type_numbers: [hidden_project.ProjectType] })
          assigned_group.maintain_projects!
          expect(assigned_group.projects).to include(hidden_project)

          get edit_project_group_path(assigned_group)
          expect(response.body).not_to include('There Are Projects in This Project Group That You Cannot Access')

          patch project_group_path(assigned_group), params: coc_filters(name: 'Assigned Group', included_coc_codes: [''], project_type_numbers: [hidden_project.ProjectType.to_s])
          expect(GrdaWarehouse::ProjectGroup.find(assigned_group.id).projects).to include(hidden_project)
        end

        it 'counts the projects in the group that the editor cannot view' do
          get edit_project_group_path(assigned_group)

          # hidden_project and confidential_project
          expect(Nokogiri::HTML(response.body).text).to include("You can't view 2 of these projects.")
        end

        it 'still counts the projects the editor cannot view after a failed save' do
          patch project_group_path(assigned_group), params: coc_filters(name: '')

          text = Nokogiri::HTML(response.body).text
          expect(text).to include("Name can't be blank")
          expect(text).to include("You can't view 2 of these projects.")
        end

        it 'shows no count when the editor can view every project in the group' do
          assigned_group.update!(options: { project_ids: [visible_project.id] })
          assigned_group.maintain_projects!

          get edit_project_group_path(assigned_group)

          text = Nokogiri::HTML(response.body).text
          expect(text).to include('Included Projects (1)')
          expect(text).not_to include("You can't view")
        end

        it 'warns when a save would remove a hidden project' do
          get edit_project_group_path(assigned_group)

          expect(response.body).to include('There Are Projects in This Project Group That You Cannot Access')
        end

        it 'warns about a hidden data source pick when a project type covers all of its projects' do
          assigned_group.update!(options: { project_type_numbers: [hidden_project.ProjectType], data_source_ids: [other_data_source.id] })
          assigned_group.maintain_projects!

          get edit_project_group_path(assigned_group)
          expect(response.body).to include('There Are Projects in This Project Group That You Cannot Access')

          patch project_group_path(assigned_group), params: coc_filters(name: '', project_type_numbers: [hidden_project.ProjectType.to_s])
          text = Nokogiri::HTML(response.body).text
          expect(text).to include("Name can't be blank")
          expect(text).to include('There Are Projects in This Project Group That You Cannot Access')
        end

        it 'does not warn about a picked project that was deleted' do
          assigned_group.update!(options: { project_ids: [visible_project.id, hidden_project.id] })
          assigned_group.maintain_projects!
          hidden_project.destroy!

          get edit_project_group_path(assigned_group)

          expect(response).to have_http_status(:ok)
          expect(response.body).not_to include('There Are Projects in This Project Group That You Cannot Access')
        end

        it 'drops an included CoC the editor is not offered on create' do
          post project_groups_path, params: coc_filters(name: 'New CoC Group')

          group = GrdaWarehouse::ProjectGroup.find_by!(name: 'New CoC Group')
          expect(group.included_coc_codes).to eq(['XX-500'])
          expect(group.projects).to contain_exactly(visible_project)
        end
      end
    end

    context 'with legacy permissions' do
      let!(:restricted_user) { create(:user) }
      let!(:restricted_role) { create(:role, can_edit_assigned_project_groups: true, can_view_projects: true) }

      before do
        restricted_user.legacy_roles << restricted_role
        access_group = create(:access_group)
        access_group.add(restricted_user)
        access_group.add_viewable(visible_project)
        access_group.add_viewable(visible_organization)
        access_group.add_viewable(assigned_group)
        restricted_user.clear_memery_cache!
        sign_in restricted_user
      end

      it_behaves_like 'a restricted editor'
    end

    context 'with ACL permissions' do
      let!(:restricted_user) { create(:acl_user) }
      let!(:restricted_role) { create(:role, can_edit_assigned_project_groups: true, can_view_projects: true) }

      before do
        collection = create(:collection)
        collection.set_viewables(
          projects: [visible_project.id],
          organizations: [visible_organization.id],
          project_groups: [assigned_group.id],
        )
        setup_access_control(restricted_user, restricted_role, collection)
        sign_in restricted_user
      end

      it_behaves_like 'a restricted editor'
    end
  end

  describe 'CoC selections' do
    before do
      # rails_helper loads the XX-5xx lookups
      { project1 => 'XX-500', project2 => 'XX-500', project3 => 'XX-501' }.each do |project, code|
        create(:hud_project_coc, data_source_id: data_source.id, ProjectID: project.ProjectID, CoCCode: code)
      end
      # XX-502 has only a project the editor can't see
      hidden = create(:hud_project, data_source: create(:grda_warehouse_data_source))
      create(:hud_project_coc, data_source_id: hidden.data_source_id, ProjectID: hidden.ProjectID, CoCCode: 'XX-502')
    end

    def filters(**overrides)
      { filters: { name: 'CoC Group', notes: '', users: [''], editor_ids: [user.id.to_s] }.merge(overrides) }
    end

    it 'creates a group from a CoC without an excluded project' do
      post project_groups_path, params: filters(included_coc_codes: ['', 'XX-500'], excluded_project_ids: [project2.id.to_s])

      group = GrdaWarehouse::ProjectGroup.find_by!(name: 'CoC Group')
      expect(group.included_coc_codes).to eq(['XX-500'])
      expect(group.projects).to contain_exactly(project1)
    end

    it 'saves an excluded CoC' do
      patch project_group_path(project_group), params: filters(data_source_ids: [data_source.id.to_s], excluded_coc_codes: ['XX-500'])

      group = GrdaWarehouse::ProjectGroup.find(project_group.id)
      expect(group.excluded_coc_codes).to eq(['XX-500'])
      expect(group.projects).to contain_exactly(project3, project4)
    end

    it 'removes the CoC when the field is cleared' do
      project_group.update!(options: { included_coc_codes: ['XX-500'] })
      project_group.maintain_projects!

      patch project_group_path(project_group), params: filters(included_coc_codes: [''], project_ids: [project3.id.to_s])

      group = GrdaWarehouse::ProjectGroup.find(project_group.id)
      expect(group.included_coc_codes).to be_empty
      expect(group.projects).to contain_exactly(project3)
    end

    it 'drops a saved included CoC the editor is not offered' do
      project_group.update!(options: { included_coc_codes: ['XX-501', 'XX-502'] })

      patch project_group_path(project_group), params: filters(included_coc_codes: ['XX-501'])

      group = GrdaWarehouse::ProjectGroup.find(project_group.id)
      expect(group.included_coc_codes).to eq(['XX-501'])
      expect(group.projects).to contain_exactly(project3)
    end

    it 'keeps a saved CoC exclusion the editor is not offered' do
      project_group.update!(options: { excluded_coc_codes: ['XX-501', 'XX-502'] })

      patch project_group_path(project_group), params: filters(excluded_coc_codes: [''])

      expect(GrdaWarehouse::ProjectGroup.find(project_group.id).excluded_coc_codes).to eq(['XX-502'])
    end

    it 'offers only CoCs with a project the editor can view, with saved codes selected' do
      project_group.update!(options: { included_coc_codes: ['XX-500'], excluded_coc_codes: ['XX-501'] })

      get edit_project_group_path(project_group)

      doc = Nokogiri::HTML(response.body)
      ['included_coc_codes', 'excluded_coc_codes'].each do |field|
        options = doc.css("select[name='filters[#{field}][]'] option").map { |o| o['value'] }.compact_blank
        expect(options).to contain_exactly('XX-500', 'XX-501')
      end
      { 'included_coc_codes' => ['XX-500'], 'excluded_coc_codes' => ['XX-501'] }.each do |field, codes|
        selected = doc.css("select[name='filters[#{field}][]'] option[selected]").map { |o| o['value'] }
        expect(selected).to eq(codes)
      end
    end

    it 'tells the editor to exclude a project by name to always leave it out' do
      get new_project_group_path

      expect(Nokogiri::HTML(response.body).text).to include('To always leave a project out, exclude it by name.')
    end

    it 'does not offer an inactive CoC' do
      GrdaWarehouse::Lookups::CocCode.where(coc_code: 'XX-501').update_all(active: false)

      get edit_project_group_path(project_group)

      options = Nokogiri::HTML(response.body).css("select[name='filters[included_coc_codes][]'] option").map { |o| o['value'] }
      expect(options.compact_blank).to eq(['XX-500'])
    end

    it 'lists the saved CoC exclusions the form does not offer' do
      GrdaWarehouse::Lookups::CocCode.where(coc_code: 'XX-501').update_all(active: false)
      project_group.update!(options: { excluded_coc_codes: ['XX-500', 'XX-501', 'XX-502'] })

      get edit_project_group_path(project_group)

      select = Nokogiri::HTML(response.body).at_css("select[name='filters[excluded_coc_codes][]']")
      hint = select.ancestors('.form-group').first.css('.form-text').text
      expect(hint).to include('XX-501', 'XX-502')
      expect(hint).not_to include('XX-500')
    end

    it 'does not offer or save a CoC assigned to the editor that has no project they can view' do
      user.access_group.update!(coc_codes: ['XX-502'])
      user.coc_codes(force_calculation: true)
      # guards the setup: the report picker's scope does return the assigned code
      expect(GrdaWarehouse::Lookups::CocCode.viewable_by(user).pluck(:coc_code)).to include('XX-502')

      get edit_project_group_path(project_group)
      options = Nokogiri::HTML(response.body).css("select[name='filters[included_coc_codes][]'] option").map { |o| o['value'] }
      expect(options.compact_blank).to contain_exactly('XX-500', 'XX-501')

      patch project_group_path(project_group), params: filters(included_coc_codes: ['XX-501', 'XX-502'])
      expect(GrdaWarehouse::ProjectGroup.find(project_group.id).included_coc_codes).to eq(['XX-501'])
    end

    it 'names the saved CoCs that saving would remove' do
      project_group.update!(options: { included_coc_codes: ['XX-500', 'XX-502'], excluded_coc_codes: ['XX-509'] })

      get edit_project_group_path(project_group)

      warning = Nokogiri::HTML(response.body).css('.alert-danger').text
      expect(warning).to include('CoC Codes Will Be Removed', 'XX-502')
      expect(warning).not_to include('XX-500')
      expect(warning).not_to include('XX-509')
    end

    it 'keeps newly chosen excluded project types selected after a failed save' do
      project_group.update!(options: { data_source_ids: [data_source.id], excluded_project_type_numbers: [1] })

      patch project_group_path(project_group), params: filters(name: '', excluded_project_type_numbers: ['', '2', '3'])

      page = Nokogiri::HTML(response.body)
      expect(page.text).to include("Name can't be blank")
      selected = page.css('#filters_excluded_project_type_numbers option[selected]').map { |option| option['value'] }
      expect(selected).to contain_exactly('2', '3')
      expect(GrdaWarehouse::ProjectGroup.find(project_group.id).filter.excluded_project_type_numbers).to eq([1])
    end

    it 'shows the create form with the error and saves nothing when the name is blank' do
      expect do
        post project_groups_path, params: filters(name: '', included_coc_codes: ['XX-500'])
      end.not_to change(GrdaWarehouse::ProjectGroup, :count)

      page = Nokogiri::HTML(response.body)
      expect(page.text).to include("Name can't be blank")
      selected = page.css("select[name='filters[included_coc_codes][]'] option[selected]").map { |option| option['value'] }
      expect(selected).to eq(['XX-500'])
    end

    context 'when finding the projects in a CoC fails' do
      before do
        allow(GrdaWarehouse::Hud::ProjectCoc).to receive(:in_coc).and_raise(ArgumentError, 'lookup failed')
      end

      it 'raises the error and does not create the group' do
        expect do
          expect do
            post project_groups_path, params: filters(included_coc_codes: ['XX-500'])
          end.to raise_error(ArgumentError, 'lookup failed')
        end.not_to change(GrdaWarehouse::ProjectGroup, :count)
      end

      it 'raises the error and does not save changes to the group' do
        expect do
          patch project_group_path(project_group), params: filters(name: 'New Name', included_coc_codes: ['XX-500'])
        end.to raise_error(ArgumentError, 'lookup failed')

        saved_group = GrdaWarehouse::ProjectGroup.find(project_group.id)
        expect(saved_group.name).to eq('Test Group')
        expect(saved_group.included_coc_codes).to be_empty
      end

      it 'does not create an editor user group for the group it did not create' do
        expect do
          expect do
            post project_groups_path, params: filters(included_coc_codes: ['XX-500'])
          end.to raise_error(ArgumentError, 'lookup failed')
        end.not_to change(UserGroup, :count)
      end

      it 'keeps the editors of the group' do
        new_editor = create(:user)
        project_group.replace_access([user], scope: :editor)

        expect do
          patch project_group_path(project_group), params: filters(included_coc_codes: ['XX-500'], editor_ids: [new_editor.id.to_s])
        end.to raise_error(ArgumentError, 'lookup failed')

        saved_group = GrdaWarehouse::ProjectGroup.find(project_group.id)
        expect(saved_group.editable_access_control.user_ids).to contain_exactly(user.id)
      end
    end

    it 'records which projects a save added or removed, and the user' do
      before = project_group.projects.pluck(:id).sort

      PaperTrailHelper.with_paper_trail do
        patch project_group_path(project_group), params: filters(included_coc_codes: ['XX-500'])
      end

      version = project_group.versions.reload.find { |v| v.changeset.key?('member_project_ids') }
      after = GrdaWarehouse::ProjectGroup.find(project_group.id).projects.pluck(:id).sort
      expect(after).not_to eq(before)
      expect(version.changeset['member_project_ids']).to eq([before, after])
      expect(version).to have_attributes(whodunnit: user.id.to_s, user_id: user.id)
    end

    it 'still names the CoCs that saving would remove after a failed save' do
      project_group.update!(options: { included_coc_codes: ['XX-500', 'XX-502'] })

      patch project_group_path(project_group), params: filters(name: '', included_coc_codes: ['XX-500'])

      warning = Nokogiri::HTML(response.body).css('.alert-danger').text
      expect(warning).to include('XX-502')
      expect(warning).not_to include('XX-500')
      expect(GrdaWarehouse::ProjectGroup.find(project_group.id).included_coc_codes).to eq(['XX-500', 'XX-502'])
    end

    it 'shows no CoC warning when every saved CoC is offered' do
      project_group.update!(options: { included_coc_codes: ['XX-500'] })

      get edit_project_group_path(project_group)

      expect(response.body).not_to include('CoC Codes Will Be Removed')
    end

    it 'lists only the picked projects under Projects, without excluded ones or ones a CoC code adds' do
      project_group.update!(options: { project_ids: [project1.id, project4.id], included_coc_codes: ['XX-500'], excluded_project_ids: [project1.id] })
      project_group.maintain_projects!
      # guards the setup: the CoC code adds a project that wasn't picked
      expect(project_group.projects).to contain_exactly(project2, project4)

      expect(listed_selections).to include('Projects' => project4.ProjectName, 'CoC Codes' => 'XX-500', 'Excluded Projects' => project1.ProjectName)
      expect(downloaded_row).to include('Projects' => project4.ProjectName, 'CoC Codes' => 'XX-500', 'Project Count' => 2)
    end

    it 'shows the CoC selections in the list' do
      project_group.update!(options: { included_coc_codes: ['XX-500'], excluded_coc_codes: ['XX-501'] })

      get project_groups_path

      text = Nokogiri::HTML(response.body).css('td.reports').text
      expect(text).to match(/CoC Codes\s*XX-500/)
      expect(text).to match(/Excluded CoC Codes\s*XX-501/)
    end
  end

  describe 'changing who has access' do
    let!(:editor) { create(:user) }
    let(:all_project_groups) { AccessGroup.system_group(:project_groups) }

    before do
      AccessGroup.maintain_system_groups(group: :project_groups)
      project_group.replace_access([editor], scope: :editor)
      project_group.update_access([editor.access_group.id, all_project_groups.id])
    end

    def save_group(**access)
      patch project_group_path(project_group), params: { filters: { name: 'Test Group', notes: '' }.merge(access) }
    end

    def saved_editor_ids
      GrdaWarehouse::ProjectGroup.find(project_group.id).editable_access_control.user_ids
    end

    def saved_access_group_ids
      GrdaWarehouse::ProjectGroup.find(project_group.id).access_group_ids
    end

    it 'removes the access both fields grant when they are cleared, except All Project Groups' do
      save_group(users: [''], editor_ids: [''])

      expect(response).to redirect_to(edit_project_group_path(project_group))
      expect(saved_editor_ids).to be_empty
      expect(saved_access_group_ids).to contain_exactly(all_project_groups.id)
    end

    it 'leaves access alone when the fields are not submitted' do
      save_group

      expect(saved_editor_ids).to contain_exactly(editor.id)
      expect(saved_access_group_ids).to contain_exactly(editor.access_group.id, all_project_groups.id)
    end

    it 'records the removal of the cleared access group only' do
      removed = PaperTrailHelper.with_paper_trail do
        save_group(users: [''])
        GrdaWarehouse::Version.where(item_type: 'GrdaWarehouse::GroupViewableEntity', event: 'destroy').map { |version| version.object['access_group_id'] }
      end

      expect(removed).to contain_exactly(editor.access_group.id)
    end

    it 'does not add inactive or system users as editors' do
      new_editor = create(:user)
      inactive_user = create(:user, active: false)
      system_user = User.setup_system_user
      # guards the setup: only being a system user rules this one out
      expect(User.active).to include(system_user)

      save_group(editor_ids: [new_editor, inactive_user, system_user].map { |user| user.id.to_s })

      expect(saved_editor_ids).to contain_exactly(new_editor.id)
    end

    it 'makes the creator and the chosen active users editors of a new group, not inactive or system users' do
      creator = create(:acl_user)
      setup_access_control(creator, create(:role, can_edit_project_groups: true), Collection.system_collection(:project_groups))
      sign_in creator
      new_editor = create(:user)
      inactive_user = create(:user, active: false)
      system_user = User.setup_system_user

      post project_groups_path, params: { filters: { name: 'New Group', notes: '', users: [''], editor_ids: ['', *[new_editor, inactive_user, system_user].map { |user| user.id.to_s }] } }

      group = GrdaWarehouse::ProjectGroup.find_by!(name: 'New Group')
      expect(group.editable_access_control.user_ids).to contain_exactly(creator.id, new_editor.id)
    end

    it 'keeps both kinds of access when granting new access fails' do
      new_editor = create(:user)
      allow_any_instance_of(UserGroup).to receive(:add).and_raise(ArgumentError, 'grant failed')

      expect do
        save_group(users: [''], editor_ids: [new_editor.id.to_s])
      end.to raise_error(ArgumentError, 'grant failed')

      expect(saved_editor_ids).to contain_exactly(editor.id)
      expect(saved_access_group_ids).to contain_exactly(editor.access_group.id, all_project_groups.id)
    end

    it 'clears cached permissions after the removal is committed' do
      databases = [ApplicationRecord, GrdaWarehouseBase]
      open_before = databases.map { |database| database.connection.open_transactions }
      at_clear = []
      allow(User).to receive(:clear_cached_permissions).and_wrap_original do |original|
        at_clear << { open: databases.map { |database| database.connection.open_transactions }, editors: UserGroupMember.where(user_id: editor.id).count }
        original.call
      end

      save_group(editor_ids: [''])

      expect(at_clear.last).to eq(open: open_before, editors: 0)
    end

    it 'clears cached permissions before checking whether the user can still edit the group' do
      calls = []
      allow(User).to receive(:clear_cached_permissions).and_wrap_original do |original|
        calls << :clear
        original.call
      end
      allow(GrdaWarehouse::ProjectGroup).to receive(:editable_by).and_wrap_original do |original, *args|
        calls << :access_check
        original.call(*args)
      end

      save_group(editor_ids: [''])

      expect(calls.last(2)).to eq([:clear, :access_check])
    end

    context 'when an assigned editor removes their own access' do
      it 'sends a legacy user to the list' do
        assigned_editor = create(:user)
        assigned_editor.legacy_roles << create(:role, can_edit_assigned_project_groups: true)
        project_group.update_access([assigned_editor.access_group.id])
        sign_in assigned_editor

        save_group(users: [''])

        expect(response).to redirect_to(project_groups_path)
        expect(saved_access_group_ids).to contain_exactly(all_project_groups.id)
      end

      it 'sends an ACL user who can no longer edit any group to their home page' do
        assigned_editor = create(:acl_user)
        project_group.replace_access([assigned_editor], scope: :editor)
        sign_in assigned_editor

        save_group(editor_ids: [''])

        expect(response).to redirect_to(root_path)
        expect(saved_editor_ids).to be_empty
      end
    end
  end

  describe 'after a failed save' do
    let!(:saved_editor) { create(:user) }
    let!(:chosen_editor) { create(:user) }

    def page
      Nokogiri::HTML(response.body)
    end

    def selected_values(field)
      page.css("select[name='filters[#{field}][]'] option[selected]").map { |option| option['value'] }
    end

    def blank_name_filters
      { filters: { name: '', notes: '', users: ['', chosen_editor.access_group.id.to_s], editor_ids: ['', chosen_editor.id.to_s] } }
    end

    it 'keeps the access chosen for a new group selected' do
      post project_groups_path, params: blank_name_filters

      expect(page.text).to include("Name can't be blank")
      expect(selected_values(:users)).to contain_exactly(chosen_editor.access_group.id.to_s)
      expect(selected_values(:editor_ids)).to contain_exactly(chosen_editor.id.to_s)
    end

    it 'keeps newly chosen access to an existing group selected without saving it' do
      project_group.replace_access([saved_editor], scope: :editor)
      project_group.update_access([saved_editor.access_group.id])

      patch project_group_path(project_group), params: blank_name_filters

      expect(page.text).to include("Name can't be blank")
      expect(selected_values(:users)).to contain_exactly(chosen_editor.access_group.id.to_s)
      expect(selected_values(:editor_ids)).to contain_exactly(chosen_editor.id.to_s)
      saved_group = GrdaWarehouse::ProjectGroup.find(project_group.id)
      expect(saved_group.access_group_ids).to contain_exactly(saved_editor.access_group.id)
      expect(saved_group.editable_access_control.user_ids).to contain_exactly(saved_editor.id)
    end

    it 'shows a create error only on the form it belongs to' do
      post project_groups_path, params: blank_name_filters
      expect(page.text).to include("Name can't be blank")

      get project_groups_path

      expect(page.text).to include('Test Group')
      expect(page.text).not_to include("Name can't be blank")
    end

    it 'shows an update error only on the form it belongs to' do
      patch project_group_path(project_group), params: blank_name_filters
      expect(page.text).to include("Name can't be blank")

      get project_groups_path

      expect(page.text).to include('Test Group')
      expect(page.text).not_to include("Name can't be blank")
    end
  end

  describe 'saved selections the pickers do not offer' do
    let(:warning) { 'There Are Projects in This Project Group That You Cannot Access' }
    let!(:untyped_project) { create(:hud_project, project_name: 'Untyped', data_source: data_source, OrganizationID: organization1.OrganizationID, ProjectType: nil) }

    def offered_project_ids
      post api_projects_path, params: { permission: :can_view_projects }
      expect(response).to have_http_status(:ok)
      Nokogiri::HTML(response.body).css('option').map { |option| option['value'].to_i }
    end

    def save_group(**filters)
      patch project_group_path(project_group), params: { filters: { name: 'Test Group', notes: '', users: [''], editor_ids: [user.id.to_s] }.merge(filters) }
      GrdaWarehouse::ProjectGroup.find(project_group.id)
    end

    it 'warns that a save drops a picked project with no project type' do
      project_group.update!(options: { project_ids: [project1.id, untyped_project.id] })
      offered = offered_project_ids
      expect(offered).to include(project1.id)
      expect(offered).not_to include(untyped_project.id)

      get edit_project_group_path(project_group)

      expect(response.body).to include(warning)
    end

    it 'warns that a save drops a confidential project from an editor who can report on it but not see its name' do
      user.legacy_roles << create(:role, can_report_on_confidential_projects: true)
      user.clear_memery_cache!
      project2.update!(confidential: true)
      project_group.update!(options: { project_ids: [project1.id, project2.id] })
      expect(GrdaWarehouse::Hud::Project.viewable_by(User.find(user.id))).to include(project2)
      offered = offered_project_ids
      expect(offered).to include(project1.id)
      expect(offered).not_to include(project2.id)

      get edit_project_group_path(project_group)

      expect(response.body).to include(warning)
    end

    it 'does not warn about a confidential project the picker offers' do
      user.legacy_roles << create(:role, can_report_on_confidential_projects: true, can_view_confidential_project_names: true)
      user.clear_memery_cache!
      project2.update!(confidential: true)
      project_group.update!(options: { project_ids: [project1.id, project2.id] })
      expect(offered_project_ids).to include(project1.id, project2.id)

      get edit_project_group_path(project_group)

      expect(response).to have_http_status(:ok)
      expect(response.body).not_to include(warning)
    end

    it 'warns that a save drops a picked project whose organization was deleted' do
      user.legacy_roles << create(:role, can_report_on_confidential_projects: true, can_view_confidential_project_names: true)
      user.clear_memery_cache!
      project_group.update!(options: { project_ids: [project1.id, project3.id] })
      organization2.destroy!
      expect(GrdaWarehouse::Hud::Project.viewable_by(User.find(user.id))).to include(project3)
      offered = offered_project_ids
      expect(offered).to include(project1.id)
      expect(offered).not_to include(project3.id)

      get edit_project_group_path(project_group)

      expect(response.body).to include(warning)
    end

    it 'warns that a save drops a confidential organization' do
      organization2.update!(confidential: true)
      project_group.update!(options: { organization_ids: [organization1.id, organization2.id] })

      get edit_project_group_path(project_group)

      page = Nokogiri::HTML(response.body)
      offered = page.css("select[name='filters[organization_ids][]'] option").map { |option| option['value'].to_i }
      expect(offered).to include(organization1.id)
      expect(offered).not_to include(organization2.id)
      expect(page.text).to include(warning)
    end

    it 'keeps the saved exclusion of a project with no project type' do
      project_group.update!(options: { organization_ids: [organization1.id], excluded_project_ids: [untyped_project.id] })

      group = save_group(organization_ids: [organization1.id.to_s], excluded_project_ids: [''])

      expect(group.excluded_project_ids).to contain_exactly(untyped_project.id)
      expect(group.projects).to contain_exactly(project1, project2)
    end

    describe 'the notice about kept project exclusions' do
      def kept_exclusions_notice
        select = Nokogiri::HTML(response.body).at_css("select[name='filters[excluded_project_ids][]']")
        select.ancestors('.form-group').first.css('.form-text').text
      end

      it 'counts the saved exclusions the picker does not offer, without deleted projects' do
        project_group.update!(options: { excluded_project_ids: [project1.id, project2.id, untyped_project.id] })
        project2.destroy!

        get edit_project_group_path(project_group)

        expect(kept_exclusions_notice).to eq("Also excluded, and kept when you save: 1 project that this form can't offer you.")
      end

      it 'is still shown after a failed save' do
        project_group.update!(options: { excluded_project_ids: [untyped_project.id] })

        save_group(name: '', excluded_project_ids: [project1.id.to_s])

        expect(Nokogiri::HTML(response.body).text).to include("Name can't be blank")
        expect(kept_exclusions_notice).to include('1 project that')
      end

      it 'is not shown when the picker offers every saved exclusion' do
        project_group.update!(options: { excluded_project_ids: [project1.id] })

        get edit_project_group_path(project_group)

        expect(kept_exclusions_notice).to be_empty
      end
    end
  end

  describe 'GET #download' do
    it 'lists the included CoC codes and keeps the date columns readable as dates' do
      create(:project_group, name: 'CoC Group', notes: 'Group notes', options: { included_coc_codes: ['XX-500'] })

      get download_project_groups_path(format: :xlsx)

      sheet = Roo::Excelx.new(StringIO.new(response.body)).sheet(0)
      headers = sheet.row(1)
      expect(headers[headers.index('Data Sources') + 1]).to eq('CoC Codes')
      row = (2..sheet.last_row).map { |i| headers.zip(sheet.row(i)).to_h }.find { |r| r['Name'] == 'CoC Group' }
      expect(row['CoC Codes']).to eq('XX-500')
      expect(row['Notes']).to eq('Group notes')
      expect(row.values_at('Created', 'Last Updated')).to all(be_a(Date))
    end
  end

  describe 'confidential names in the list and download' do
    let(:placeholders) { { project: GrdaWarehouse::Hud::Project.confidential_project_name, organization: GrdaWarehouse::Hud::Organization.confidential_organization_name } }

    before do
      project1.update!(ProjectName: 'Open Shelter')
      project2.update!(ProjectName: 'Secret Shelter', confidential: true)
      project3.update!(ProjectName: 'Secret Exclusion', confidential: true)
      organization1.update!(OrganizationName: 'Open Agency')
      organization2.update!(OrganizationName: 'Secret Agency', confidential: true)
      project_group.update!(
        options: {
          project_ids: [project1.id, project2.id],
          organization_ids: [organization1.id, organization2.id],
          excluded_project_ids: [project3.id],
        },
      )
    end

    it 'masks them in the list for an editor without permission to see them' do
      selections = listed_selections

      expect(selections['Projects'].split(' and ')).to contain_exactly('Open Shelter', placeholders[:project])
      expect(selections['Organizations'].split(' and ')).to contain_exactly('Open Agency', placeholders[:organization])
      expect(selections['Excluded Projects']).to eq(placeholders[:project])
    end

    it 'masks them in the download for an editor without permission to see them' do
      row = downloaded_row

      expect(row['Projects'].split(', ')).to contain_exactly('Open Shelter', placeholders[:project])
      expect(row['Organizations'].split(', ')).to contain_exactly('Open Agency', placeholders[:organization])
    end

    context 'when a project is confidential only through its organization' do
      before do
        project4.update!(ProjectName: 'Unflagged Shelter', confidential: false)
        project_group.update!(options: { project_ids: [project1.id, project4.id] })
      end

      it 'masks its name in the list' do
        expect(listed_selections['Projects'].split(' and ')).to contain_exactly('Open Shelter', placeholders[:project])
      end

      it 'masks its name in the download' do
        expect(downloaded_row['Projects'].split(', ')).to contain_exactly('Open Shelter', placeholders[:project])
      end
    end

    it 'shows them to an editor with permission to see them' do
      user.legacy_roles << create(:role, can_view_confidential_project_names: true)
      user.clear_memery_cache!

      selections = listed_selections
      expect(selections['Projects'].split(' and ')).to contain_exactly('Open Shelter', 'Secret Shelter')
      expect(selections['Organizations'].split(' and ')).to contain_exactly('Open Agency', 'Secret Agency')
      expect(selections['Excluded Projects']).to eq('Secret Exclusion')

      row = downloaded_row
      expect(row['Projects'].split(', ')).to contain_exactly('Open Shelter', 'Secret Shelter')
      expect(row['Organizations'].split(', ')).to contain_exactly('Open Agency', 'Secret Agency')
    end

    context 'when an ACL editor can see confidential names at only one of the projects' do
      let(:acl_editor) { create(:acl_user) }

      before do
        project4.update!(ProjectName: 'Ungranted Shelter', confidential: true)
        project_group.update!(
          options: {
            project_ids: [project2.id, project4.id],
            organization_ids: [organization2.id],
            excluded_project_ids: [project3.id],
          },
        )
        name_role = create(:role, can_view_projects: true, can_view_confidential_project_names: true)
        grant_project_access(acl_editor, name_role, [project2], mode: :acl)
        # A separate role, so the grant on the group can't supply the permission to see names
        edit_role = create(:role, can_edit_assigned_project_groups: true)
        grant_project_group_access(acl_editor, edit_role, [project_group], mode: :acl)
        sign_in acl_editor
      end

      it 'shows only that project name in the list' do
        selections = listed_selections

        expect(selections['Projects'].split(' and ')).to contain_exactly('Secret Shelter', placeholders[:project])
        expect(selections['Organizations']).to eq(placeholders[:organization])
        expect(selections['Excluded Projects']).to eq(placeholders[:project])
      end

      it 'shows only that project name in the download' do
        row = downloaded_row

        expect(row['Projects'].split(', ')).to contain_exactly('Secret Shelter', placeholders[:project])
        expect(row['Organizations']).to eq(placeholders[:organization])
      end
    end
  end

  describe 'legacy user with can_edit_project_groups' do
    it 'can edit any group' do
      get edit_project_group_path(project_group_2)
      expect(response).to have_http_status(:ok)
    end
  end

  # Regression coverage: this form is a project-management CRUD context (gated
  # by can_edit_some_project_groups), not a report-queuing context, so its
  # Organizations/Data Sources dropdowns must be scoped by can_view_projects,
  # not the can_view_assigned_reports default used by report filter forms.
  describe 'GET #new for an ACL user with can_view_projects but not can_view_assigned_reports' do
    let!(:acl_user) { create(:acl_user) }
    let!(:project_groups_role) { create(:role, can_edit_project_groups: true, can_view_projects: true) }
    let!(:collection) { create(:collection) }

    before do
      collection.set_viewables(data_sources: [data_source.id])
      setup_access_control(acl_user, project_groups_role, collection)
      sign_in(acl_user)
    end

    it 'populates the Organizations and Data Sources dropdowns' do
      get new_project_group_path
      expect(response).to have_http_status(:ok)
      doc = Nokogiri::HTML(response.body)
      expect(doc.at_css('select[name="filters[organization_ids][]"]').css('option')).not_to be_empty
      expect(doc.at_css('select[name="filters[data_source_ids][]"]').css('option')).not_to be_empty
    end

    it 'scopes the Projects pickers by can_view_projects' do
      get new_project_group_path
      doc = Nokogiri::HTML(response.body)
      paths = ['project_ids', 'excluded_project_ids'].map do |field|
        doc.at_css("select[name=\"filters[#{field}][]\"]")['data-collection-path']
      end
      expect(paths).to all(include('permission=can_view_projects'))
    end

    it 'offers and saves CoC codes by can_view_projects' do
      create(:hud_project_coc, data_source_id: data_source.id, ProjectID: project1.ProjectID, CoCCode: 'XX-500')

      get new_project_group_path
      options = Nokogiri::HTML(response.body).css('select[name="filters[included_coc_codes][]"] option').map { |o| o['value'] }
      expect(options.compact_blank).to eq(['XX-500'])

      post project_groups_path, params: { filters: { name: 'ACL CoC Group', notes: '', included_coc_codes: ['XX-500'], users: [''], editor_ids: [''] } }
      group = GrdaWarehouse::ProjectGroup.find_by!(name: 'ACL CoC Group')
      expect(group.included_coc_codes).to eq(['XX-500'])
      expect(group.projects).to contain_exactly(project1)
    end
  end
end
