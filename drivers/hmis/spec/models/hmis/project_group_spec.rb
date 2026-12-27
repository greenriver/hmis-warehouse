###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Hmis::ProjectGroup, type: :model do
  let!(:hmis_ds) { create(:hmis_data_source) }
  let!(:o1) { create(:hmis_hud_organization, data_source: hmis_ds) }
  let!(:o2) { create(:hmis_hud_organization, data_source: hmis_ds) }
  let!(:p1_o1) { create(:hmis_hud_project, data_source: hmis_ds, organization: o1, project_type: 1) }
  let!(:p2_o2) { create(:hmis_hud_project, data_source: hmis_ds, organization: o2, project_type: 2) }
  let!(:p3_o2) { create(:hmis_hud_project, data_source: hmis_ds, organization: o2, project_type: 3) }
  let!(:p4_o2) { create(:hmis_hud_project, data_source: hmis_ds, organization: o2, project_type: 4) }

  # project in another non-HMIS data source
  let!(:non_hmis_project) { create(:hmis_hud_project, data_source: create(:source_data_source)) }

  describe '.project_ids_for' do
    let!(:project_group) { create(:hmis_project_group, data_source: hmis_ds, with_projects: [p1_o1]) }

    it 'returns project ids for the group' do
      expect(described_class.project_ids_for(project_group.id)).to eq([p1_o1.id])
    end

    it 'returns an empty array for an unknown group' do
      expect(described_class.project_ids_for(-1)).to eq([])
    end
  end

  describe 'access scopes' do
    let!(:non_admin_user) do
      hmis_user = create(:hmis_user, data_source: hmis_ds)
      create_access_control(hmis_user, o1, without_permission: [:can_administer_hmis])
      hmis_user
    end
    let!(:admin_user) do
      hmis_user = create(:hmis_user, data_source: hmis_ds)
      create_access_control(hmis_user, hmis_ds)
      hmis_user
    end
    let!(:project_group) { create(:hmis_project_group, data_source: hmis_ds) }

    it 'allows admin users to view project groups' do
      expect(Hmis::ProjectGroup.viewable_by(admin_user)).to include(project_group)
    end
    it 'allows admin users to edit project groups' do
      expect(Hmis::ProjectGroup.editable_by(admin_user)).to include(project_group)
    end
    it 'disallows non-admin users from viewing project groups' do
      expect(Hmis::ProjectGroup.viewable_by(non_admin_user)).to be_empty
    end
    it 'disallows non-admin users from editing project groups' do
      expect(Hmis::ProjectGroup.editable_by(non_admin_user)).to be_empty
    end
  end

  describe 'project evaluation' do
    context 'when both inclusion and exclusion criteria are specified' do
      let(:project_group) do
        create(:hmis_project_group,
               data_source: hmis_ds,
               inclusion_criteria: {
                 all_projects_in_data_source: true,
               }.to_json,
               exclusion_criteria: {
                 project_ids: [p1_o1.id],
                 project_type_numbers: [2],
               }.to_json)
      end

      it 'evaluates effective_project_ids correctly' do
        expected = hmis_ds.projects.where.not(project_type: 2).where.not(id: p1_o1.id).pluck(:id)

        # check effective_project_ids
        expect(project_group.effective_project_ids).to contain_exactly(*expected)

        # sanity check effective_project_ids for each criteria
        expect(project_group.parsed_inclusion_criteria.effective_project_ids).to contain_exactly(*hmis_ds.projects.map(&:id))
        expect(project_group.parsed_exclusion_criteria.effective_project_ids).to contain_exactly(p1_o1.id, p2_o2.id)
      end

      it 'maintains projects correctly' do
        expected = hmis_ds.projects.where.not(project_type: 2).where.not(id: p1_o1.id).pluck(:id)

        # check maintained projects
        expect(project_group.projects.map(&:id)).to contain_exactly(*expected)
      end
    end

    context 'when exclusion criteria include organization_ids' do
      let(:project_group) do
        create(:hmis_project_group,
               data_source: hmis_ds,
               inclusion_criteria: {
                 all_projects_in_data_source: true,
               }.to_json,
               exclusion_criteria: {
                 organization_ids: [o2.id],
               }.to_json)
      end

      it 'excludes all projects belonging to the specified organizations' do
        expected = [p1_o1.id]

        expect(project_group.effective_project_ids).to contain_exactly(*expected)
        expect(project_group.parsed_exclusion_criteria.effective_project_ids).to contain_exactly(p2_o2.id, p3_o2.id, p4_o2.id)
      end
    end

    context 'when inclusion criteria include coc_codes' do
      let!(:p1_coc) { create(:hmis_hud_project_coc, data_source: hmis_ds, project: p1_o1, CoCCode: 'MA-500') }
      let!(:p2_coc) { create(:hmis_hud_project_coc, data_source: hmis_ds, project: p2_o2, CoCCode: 'MA-501') }
      let(:project_group) do
        create(:hmis_project_group,
               data_source: hmis_ds,
               inclusion_criteria: {
                 coc_codes: ['MA-500'],
               }.to_json)
      end

      it 'includes projects with a matching ProjectCoC record' do
        expect(project_group.effective_project_ids).to contain_exactly(p1_o1.id)
      end

      it 'maintains projects correctly' do
        project_group.maintain_projects!
        expect(project_group.projects.map(&:id)).to contain_exactly(p1_o1.id)
      end
    end

    context 'when exclusion criteria include coc_codes' do
      let!(:p1_coc) { create(:hmis_hud_project_coc, data_source: hmis_ds, project: p1_o1, CoCCode: 'MA-500') }
      let!(:p2_coc) { create(:hmis_hud_project_coc, data_source: hmis_ds, project: p2_o2, CoCCode: 'MA-501') }
      let(:project_group) do
        create(:hmis_project_group,
               data_source: hmis_ds,
               inclusion_criteria: {
                 all_projects_in_data_source: true,
               }.to_json,
               exclusion_criteria: {
                 coc_codes: ['MA-501'],
               }.to_json)
      end

      it 'excludes projects with a matching ProjectCoC record' do
        expect(project_group.effective_project_ids).to contain_exactly(p1_o1.id, p3_o2.id, p4_o2.id)
        expect(project_group.parsed_exclusion_criteria.effective_project_ids).to contain_exactly(p2_o2.id)
      end
    end

    context 'when exclusion criteria exclude closed projects' do
      let!(:closed_project) do
        create(:hmis_hud_project, data_source: hmis_ds, organization: o2, OperatingEndDate: 1.day.ago)
      end
      let(:project_group) do
        create(:hmis_project_group,
               data_source: hmis_ds,
               inclusion_criteria: {
                 all_projects_in_data_source: true,
               }.to_json,
               exclusion_criteria: {
                 closed_projects: true,
               }.to_json)
      end

      it 'excludes projects that are not currently open' do
        expect(project_group.effective_project_ids).not_to include(closed_project.id)
        expect(project_group.parsed_exclusion_criteria.effective_project_ids).to include(closed_project.id)
      end

      it 'maintains projects correctly' do
        project_group.maintain_projects!
        expect(project_group.projects.map(&:id)).not_to include(closed_project.id)
      end
    end
  end

  describe '.maintain_project_lists!' do
    it 'applies criteria saved while maintenance is running' do
      create(:hmis_project_group, data_source: hmis_ds, inclusion_criteria: { project_ids: [p1_o1.id.to_s] }.to_json)
      later_group = create(:hmis_project_group, data_source: hmis_ds, inclusion_criteria: { project_ids: [p1_o1.id.to_s] }.to_json)
      saved = false
      allow(Hmis::ProjectGroupCriteria).to receive(:new).and_wrap_original do |original, *args, **options|
        unless saved
          saved = true
          described_class.find(later_group.id).update!(inclusion_criteria: { project_ids: [p2_o2.id.to_s] }.to_json)
        end
        original.call(*args, **options)
      end

      described_class.maintain_project_lists!

      expect(described_class.find(later_group.id).projects).to contain_exactly(p2_o2)
    end
  end

  describe 'membership history' do
    around { |example| PaperTrailHelper.with_paper_trail { example.run } }

    def membership_changes(group)
      group.versions.reload.filter_map { |version| version.changeset['member_project_ids'] }
    end

    it 'records the project ids before and after a change, and who made it' do
      group = create(:hmis_project_group, data_source: hmis_ds, with_projects: [p1_o1, p2_o2])
      group.update!(inclusion_criteria: { project_ids: [p2_o2.id.to_s, p3_o2.id.to_s] }.to_json)

      PaperTrail.request(whodunnit: '42') { described_class.find(group.id).maintain_projects! }

      expect(membership_changes(group)).to eq(
        [
          [[], [p1_o1.id, p2_o2.id].sort],
          [[p1_o1.id, p2_o2.id].sort, [p2_o2.id, p3_o2.id].sort],
        ],
      )
      expect(group.versions.last).to have_attributes(event: 'update', whodunnit: '42')
    end

    it 'records a project the scheduled rebuild adds, and nothing when the projects are unchanged' do
      group = create(:hmis_project_group, data_source: hmis_ds, inclusion_criteria: { project_type_numbers: [1] }.to_json)
      added = create(:hmis_hud_project, data_source: hmis_ds, organization: o1, project_type: 1)

      expect { 2.times { described_class.maintain_project_lists! } }.
        to change { membership_changes(group).count }.by(1)
      expect(membership_changes(group).last).to eq([[p1_o1.id], [p1_o1.id, added.id].sort])
    end
  end

  describe '#markdown_notes' do
    subject(:group) { build(:hmis_project_group, data_source: hmis_ds) }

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
      expect(group.markdown_notes).not_to include('<script>')
      expect(group.markdown_notes).not_to include('&lt;script&gt;')
    end

    it 'drops javascript: links' do
      group.notes = '[click me](javascript:alert(1))'
      expect(group.markdown_notes).not_to include('href="javascript:')
    end
  end
end
