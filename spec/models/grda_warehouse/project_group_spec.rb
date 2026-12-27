###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'

RSpec.describe GrdaWarehouse::ProjectGroup, type: :model do
  include AccessControlSetup

  let!(:ds) { create :data_source_fixed_id }
  let!(:project1) { create :grda_warehouse_hud_project, ProjectID: 958 }
  let!(:project2) { create :grda_warehouse_hud_project, ProjectID: 882 }
  let!(:project3) { create :grda_warehouse_hud_project, ProjectID: 240 }

  describe 'viewable_by followed by a merge on project group id' do
    let!(:user) { create :acl_user }
    let!(:report_role) { create :assigned_report_viewer }
    let!(:collection) { create :collection }
    let!(:visible_group) { create :project_group }
    let!(:invisible_group) { create :project_group }

    before do
      collection.set_viewables({ project_groups: [visible_group.id] })
      setup_access_control(user, report_role, collection)
    end

    it 'does not widen to an invisible project group' do
      scope = described_class.viewable_by(user).merge(described_class.where(id: invisible_group.id))
      expect(scope.pluck(:id)).to be_empty
    end

    it 'intersects with the merged ids' do
      scope = described_class.viewable_by(user).merge(described_class.where(id: [visible_group.id, invisible_group.id]))
      expect(scope.pluck(:id)).to eq [visible_group.id]
    end
  end

  describe 'maintain_projects!' do
    let!(:organization) { create :grda_warehouse_hud_organization }
    let!(:open_project) { create :grda_warehouse_hud_project, OrganizationID: organization.OrganizationID }
    let!(:confidential_project) do
      create :grda_warehouse_hud_project, OrganizationID: organization.OrganizationID, confidential: true
    end

    # Confidential projects are left out by SystemProjectHudFilter#all_project_scope, not by
    # the system user's permissions, so the result is the same whatever the system user can see
    shared_examples 'leaves confidential projects out of broad selections' do
      it 'leaves confidential projects out of an organization selection' do
        group = create :project_group, options: { organization_ids: [organization.id] }
        group.maintain_projects!

        expect(group.projects.pluck(:id)).to eq [open_project.id]
      end

      it 'leaves confidential projects out of a data source selection' do
        group = create :project_group, options: { data_source_ids: [ds.id] }
        group.maintain_projects!

        expect(group.projects.pluck(:id)).to include open_project.id
        expect(group.projects.pluck(:id)).not_to include confidential_project.id
      end

      it 'leaves confidential projects out of a project type selection' do
        open_project.update!(ProjectType: 1)
        confidential_project.update!(ProjectType: 1)
        group = create :project_group, options: { project_type_numbers: [1] }
        group.maintain_projects!

        expect(group.projects.pluck(:id)).to include open_project.id
        expect(group.projects.pluck(:id)).not_to include confidential_project.id
      end
    end

    context 'when the system user has no project access' do
      include_examples 'leaves confidential projects out of broad selections'
    end

    context 'when the system user can report on every project, including confidential ones' do
      before do
        system_user = User.setup_system_user
        role = create(
          :assigned_report_viewer,
          can_view_projects: true,
          can_report_on_confidential_projects: true,
        )
        all_projects = GrdaWarehouse::Hud::Project.all.to_a
        mode = system_user.using_acls? ? :acl : :legacy
        grant_project_access(system_user, role, all_projects, mode: mode)

        reportable_projects = GrdaWarehouse::Hud::Project.viewable_by(
          system_user,
          permission: :can_view_assigned_reports,
        )
        expect(reportable_projects.pluck(:id)).to include confidential_project.id
      end

      include_examples 'leaves confidential projects out of broad selections'
    end

    it 'keeps confidential projects picked by name' do
      group = create :project_group, options: { project_ids: [open_project.id, confidential_project.id] }
      group.maintain_projects!

      expect(group.projects.pluck(:id)).to contain_exactly(open_project.id, confidential_project.id)
    end

    it 'keeps the projects of a group with no options during hourly maintenance' do
      group = create :project_group, options: {}, projects: [open_project, confidential_project]

      described_class.maintain_project_lists!

      saved_group = described_class.find(group.id)
      expect(saved_group.projects).to contain_exactly(open_project, confidential_project)
      expect(saved_group.project_ids).to contain_exactly(open_project.id, confidential_project.id)
    end

    it 'keeps the projects of a group with a blank name and no options, and maintains the groups after it' do
      unnamed = create :project_group, options: {}, projects: [open_project]
      unnamed.update_columns(name: '')
      later_group = create :project_group, options: { project_ids: [confidential_project.id] }

      described_class.maintain_project_lists!

      expect(described_class.find(unnamed.id).projects).to contain_exactly(open_project)
      expect(described_class.find(later_group.id).projects).to contain_exactly(confidential_project)
    end

    it 'applies options saved while hourly maintenance is running' do
      first_group = create :project_group, options: { project_ids: [open_project.id] }
      later_group = create :project_group, options: { project_ids: [open_project.id] }
      allow(Filters::SystemProjectHudFilter).to receive(:for_project_group).and_wrap_original do |original, group|
        described_class.find(later_group.id).update!(options: { project_ids: [confidential_project.id] }) if group.id == first_group.id
        original.call(group)
      end

      described_class.maintain_project_lists!

      expect(described_class.find(later_group.id).projects).to contain_exactly(confidential_project)
    end

    it 'adds newly matching non-confidential projects during hourly maintenance' do
      open_project.update!(ProjectType: 1)
      group = create :project_group, options: { project_type_numbers: [1] }
      group.maintain_projects!
      expect(group.projects.pluck(:id)).to eq [open_project.id]

      new_open_project = create(
        :grda_warehouse_hud_project,
        ProjectType: 1,
        OrganizationID: organization.OrganizationID,
      )
      new_confidential_project = create(
        :grda_warehouse_hud_project,
        ProjectType: 1,
        OrganizationID: organization.OrganizationID,
        confidential: true,
      )
      described_class.maintain_project_lists!

      group_project_ids = group.reload.projects.pluck(:id)
      expect(group_project_ids).to contain_exactly(open_project.id, new_open_project.id)
      expect(group_project_ids).not_to include new_confidential_project.id
    end

    it 'keeps directly listed projects when the system user has no project access yet' do
      group = create :project_group, options: { project_ids: [open_project.id] }
      # e.g. a new data source before the delayed system group maintenance has run
      GrdaWarehouse::GroupViewableEntity.delete_all
      expect(GrdaWarehouse::Hud::Project.viewable_by(User.setup_system_user, permission: :can_view_assigned_reports)).to be_empty

      group.maintain_projects!

      expect(group.projects.pluck(:id)).to eq [open_project.id]
    end
  end

  describe 'CoC selections' do
    let!(:organization) { create :grda_warehouse_hud_organization }
    let!(:project_500) { create_project('XX-500') }
    let!(:other_project_500) { create_project('XX-500', ProjectType: 1) }
    let!(:project_501) { create_project('XX-501') }

    # A prefixed ProjectID can't collide with the numeric ids hardcoded at the top of this file
    def create_project(*coc_codes, **attributes)
      @coc_project_count = @coc_project_count.to_i + 1
      project = create(:grda_warehouse_hud_project, ProjectID: "COC-#{@coc_project_count}", OrganizationID: organization.OrganizationID, ProjectType: 0, **attributes)
      coc_codes.each { |code| add_coc(project, code) }
      project
    end

    def add_coc(project, code)
      create(:hud_project_coc, data_source_id: project.data_source_id, ProjectID: project.ProjectID, CoCCode: code)
    end

    def resolved_ids(options)
      group = create(:project_group, options: options)
      group.maintain_projects!
      group.projects.pluck(:id)
    end

    it 'adds the projects in an included CoC' do
      expect(resolved_ids(included_coc_codes: ['XX-500'])).to contain_exactly(project_500.id, other_project_500.id)
    end

    it 'adds to the other selections instead of narrowing them' do
      ids = resolved_ids(included_coc_codes: ['XX-500'], project_ids: [project_501.id])
      expect(ids).to contain_exactly(project_500.id, other_project_500.id, project_501.id)
    end

    it 'removes excluded projects from an included CoC' do
      ids = resolved_ids(included_coc_codes: ['XX-500'], excluded_project_ids: [other_project_500.id])
      expect(ids).to contain_exactly(project_500.id)
    end

    it 'removes excluded project types from an included CoC' do
      ids = resolved_ids(included_coc_codes: ['XX-500'], excluded_project_type_numbers: [1])
      expect(ids).to contain_exactly(project_500.id)
    end

    it 'removes projects in an excluded CoC from the other selections' do
      ids = resolved_ids(organization_ids: [organization.id], excluded_coc_codes: ['XX-500'])
      expect(ids).to contain_exactly(project_501.id)
    end

    it 'removes a project that is in both an included and an excluded CoC' do
      create_project('XX-500', 'XX-501')
      ids = resolved_ids(included_coc_codes: ['XX-500'], excluded_coc_codes: ['XX-501'])
      expect(ids).to contain_exactly(project_500.id, other_project_500.id)
    end

    it 'leaves out confidential projects unless they are picked by name' do
      confidential = create_project('XX-500', confidential: true)

      expect(resolved_ids(included_coc_codes: ['XX-500'])).to contain_exactly(project_500.id, other_project_500.id)
      expect(resolved_ids(included_coc_codes: ['XX-500'], project_ids: [confidential.id])).
        to contain_exactly(project_500.id, other_project_500.id, confidential.id)
    end

    it 'removes a confidential project picked by name when its CoC is excluded' do
      confidential = create_project('XX-500', confidential: true)

      ids = resolved_ids(project_ids: [confidential.id, project_501.id], excluded_coc_codes: ['XX-500'])
      expect(ids).to contain_exactly(project_501.id)
    end

    it 'ignores codes saved under the old coc_codes key' do
      ids = resolved_ids(coc_codes: ['XX-500'], project_ids: [project_501.id])
      expect(ids).to contain_exactly(project_501.id)
    end

    it 'follows projects that join and leave the CoC during hourly maintenance' do
      group = create(:project_group, options: { included_coc_codes: ['XX-500'] })
      group.maintain_projects!
      project_500.project_cocs.each(&:destroy)
      add_coc(project_501, 'XX-500')

      described_class.maintain_project_lists!

      expect(group.reload.projects.pluck(:id)).to contain_exactly(other_project_500.id, project_501.id)
    end

    it 'adds a project back when its excluded CoC record is deleted' do
      group = create(:project_group, options: { organization_ids: [organization.id], excluded_coc_codes: ['XX-501'] })
      group.maintain_projects!
      expect(group.projects.pluck(:id)).to contain_exactly(project_500.id, other_project_500.id)
      project_501.project_cocs.each(&:destroy)

      described_class.maintain_project_lists!

      expect(group.reload.projects.pluck(:id)).to contain_exactly(project_500.id, other_project_500.id, project_501.id)
    end

    it 'applies the saved CoC selections to an import and returns the rows they leave out' do
      picked = create_project
      group = create(:project_group, options: { included_coc_codes: ['XX-500'], excluded_coc_codes: ['XX-501'] })
      csv = CSV.generate do |rows|
        rows << described_class.expected_csv_headers
        [picked, project_501].each { |project| rows << [group.name, project.ProjectName, project.ProjectID, project.data_source_id] }
      end
      file = instance_double(ActionDispatch::Http::UploadedFile, content_type: 'text/csv', read: csv)

      errors = described_class.import_csv(file)

      expect(errors).to contain_exactly(
        a_hash_including('ProjectGroupName' => group.name, 'ProjectID' => project_501.ProjectID, 'data_source_id' => project_501.data_source_id.to_s),
      )

      expect(described_class.find(group.id).projects.pluck(:id)).to contain_exactly(project_500.id, other_project_500.id, picked.id)
    end

    it 'limits a HUD report to the CoC without the excluded projects' do
      group = create(
        :project_group,
        options: { included_coc_codes: ['XX-500'], project_ids: [project_501.id], excluded_project_ids: [other_project_500.id] },
      )
      group.maintain_projects!
      report_user = create(:acl_user)
      collection = create(:collection)
      collection.set_viewables(data_sources: [ds.id], project_groups: [group.id])
      setup_access_control(report_user, create(:assigned_report_viewer), collection)

      filter = Filters::HudFilterBase.new(user_id: report_user.id).
        update(project_group_ids: [group.id], coc_codes: ['XX-500'])

      expect(filter.effective_project_ids).to contain_exactly(project_500.id)
    end
  end

  describe 'membership history' do
    let!(:project_group) { create :project_group, options: { project_ids: [project1.id, project2.id] } }

    around { |example| PaperTrailHelper.with_paper_trail { example.run } }

    def membership_changes(group)
      group.versions.reload.filter_map { |version| version.changeset['member_project_ids'] }
    end

    it 'records the project ids before and after a change, and who made it' do
      project_group.maintain_projects!
      project_group.update!(options: { project_ids: [project2.id, project3.id] })

      PaperTrail.request(whodunnit: '42') { project_group.maintain_projects! }

      expect(membership_changes(project_group)).to eq(
        [
          [[], [project1.id, project2.id].sort],
          [[project1.id, project2.id].sort, [project2.id, project3.id].sort],
        ],
      )
      expect(project_group.versions.last).to have_attributes(event: 'update', whodunnit: '42')
    end

    it 'records a project the scheduled rebuild adds, and nothing when the projects are unchanged' do
      organization = create(:grda_warehouse_hud_organization)
      attributes = { OrganizationID: organization.OrganizationID, ProjectType: 1 }
      original = create(:grda_warehouse_hud_project, **attributes)
      project_group.update!(options: { project_type_numbers: [1] })
      described_class.maintain_project_lists!
      added = create(:grda_warehouse_hud_project, **attributes)

      expect { 2.times { described_class.maintain_project_lists! } }.
        to change { membership_changes(project_group).count }.by(1)
      expect(membership_changes(project_group).last).to eq([[original.id], [original.id, added.id].sort])
    end

    it 'records an import as one change' do
      project_group.maintain_projects!
      csv = CSV.generate do |rows|
        rows << described_class.expected_csv_headers
        rows << [project_group.name, project3.ProjectName, project3.ProjectID, project3.data_source_id]
      end
      file = instance_double(ActionDispatch::Http::UploadedFile, content_type: 'text/csv', read: csv)

      expect { described_class.import_csv(file) }.
        to change { membership_changes(project_group).count }.by(1)
      expect(membership_changes(project_group).last).to eq([[project1.id, project2.id].sort, [project3.id]])
    end
  end

  describe 'Initial import' do
    before do
      file = Rack::Test::UploadedFile.new('spec/fixtures/files/project_groups/project_group_import.xlsx', 'application/xlsx')
      GrdaWarehouse::ProjectGroup.import_csv(file)
    end
    it 'creates 2 project groups' do
      expect(GrdaWarehouse::ProjectGroup.count).to eq 2
    end
    it 'adds 3 projects to each group (ignoring bad data)' do
      expect(GrdaWarehouse::ProjectGroup.all.map { |pg| pg.projects.count }).to eq [3, 3]
    end

    describe 'After second import' do
      before do
        file = Rack::Test::UploadedFile.new('spec/fixtures/files/project_groups/project_group_import_second.xlsx', 'application/xlsx')
        GrdaWarehouse::ProjectGroup.import_csv(file)
      end

      it 'the first project group has 2 projects' do
        expect(GrdaWarehouse::ProjectGroup.find_by(name: 'Sample Project Group').projects.count).to eq 2
      end

      it 'the second project group still has 3 projects' do
        expect(GrdaWarehouse::ProjectGroup.find_by(name: 'Second Sample Project Group').projects.count).to eq 3
      end
    end
  end

  describe '#system_collection' do
    let(:user) { create(:user) }
    let(:user_2) { create(:user) }
    let(:project_group) { create(:project_group, name: 'Old Name') }

    it 'returns the same system collection when the name changes and replace_access is called' do
      original_collection = project_group.system_collection
      original_viewable_user_group = project_group.system_viewable_user_group
      original_editable_user_group = project_group.system_editable_user_group
      project_group.replace_access(user, scope: :editor)

      # Verify the original collection name matches ProjectGroup's name
      expect(original_collection.name).to eq('Old Name')

      # This is a regression catch, historically, changing the project name
      # would cause a new collection and user_group to be created
      # Update the ProjectGroup's name
      project_group.update!(name: 'New Name')

      # Calling replace_access (which triggers the entity access logic)
      project_group.replace_access([user, user_2], scope: :editor)

      # Force re-calculation
      project_group.instance_variable_set(:@system_collection, nil)
      project_group.instance_variable_set(:@system_viewable_user_group, nil)
      project_group.instance_variable_set(:@system_editable_user_group, nil)
      updated_collection = project_group.system_collection
      updated_viewable_user_group = project_group.system_viewable_user_group
      updated_editable_user_group = project_group.system_editable_user_group

      # Confirm the IDs have not changed (i.e., it's still the same record)
      expect(updated_collection.id).to eq(original_collection.id)
      expect(updated_viewable_user_group.id).to eq(original_viewable_user_group.id)
      expect(updated_editable_user_group.id).to eq(original_editable_user_group.id)
      # Confirm the collection's name has been updated to match the new ProjectGroup name
      expect(updated_collection.name).to eq('New Name')
    end
  end

  describe '.editable_by' do
    let!(:group_1) { create(:project_group, skip_maintain_system_group: true) }
    let!(:group_2) { create(:project_group, skip_maintain_system_group: true) }

    it 'returns no groups for an ACL user with none of the editable permissions' do
      acl_user = create(:acl_user)
      role = create(:role, can_view_projects: true)
      collection = create(:collection)
      collection.set_viewables(project_groups: [group_1.id])
      setup_access_control(acl_user, role, collection)

      expect(GrdaWarehouse::ProjectGroup.editable_by(acl_user)).to be_empty
      expect(GrdaWarehouse::ProjectGroup.where(id: group_1.id).editable_by(acl_user)).to be_empty
    end

    it 'returns every group for a legacy user with can_edit_project_groups' do
      legacy_user = create(:user)
      legacy_user.legacy_roles << create(:role, can_edit_project_groups: true)

      expect(GrdaWarehouse::ProjectGroup.editable_by(legacy_user)).to include(group_1, group_2)
      chained = GrdaWarehouse::ProjectGroup.editable_by(legacy_user).includes(:projects).order(name: :asc)
      expect(chained).to include(group_1, group_2)
      expect(GrdaWarehouse::ProjectGroup.where(id: group_1.id).editable_by(legacy_user)).to contain_exactly(group_1)
    end
  end

  describe '#markdown_notes' do
    subject(:group) { build(:project_group, skip_maintain_system_group: true) }

    it 'renders markdown to html' do
      group.notes = '**bold**'
      expect(group.markdown_notes).to include('<strong>bold</strong>')
    end

    it 'returns empty string for blank notes' do
      group.notes = nil
      expect(group.markdown_notes).to eq('')
      group.notes = ''
      expect(group.markdown_notes).to eq('')
    end

    it 'strips script tags to prevent XSS' do
      group.notes = '<script>alert("xss")</script>'
      # filter_html removes the tag; text content remains as harmless plain text
      expect(group.markdown_notes).not_to include('<script>')
      expect(group.markdown_notes).not_to include('&lt;script&gt;')
    end

    it 'strips raw html tags' do
      group.notes = '<b>bold</b>'
      expect(group.markdown_notes).not_to include('<b>')
      expect(group.markdown_notes).not_to include('&lt;b&gt;')
    end

    it 'drops javascript: links' do
      group.notes = '[click me](javascript:alert(1))'
      expect(group.markdown_notes).not_to include('href="javascript:')
    end
  end
end
