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

  describe 'slug' do
    def build_group(slug, data_source: hmis_ds)
      build(:hmis_project_group, data_source: data_source, slug: slug)
    end

    it 'is valid without a slug' do
      expect(build_group(nil)).to be_valid
    end

    ['mar-projects', 'yhdp_2026'].each do |slug|
      it "accepts #{slug}" do
        expect(build_group(slug)).to be_valid
      end
    end

    ['mar projects', '-mar', 'mar--x', 'a' * 101].each do |slug|
      it "rejects #{slug.truncate(12).inspect}" do
        group = build_group(slug)
        expect(group).not_to be_valid
        expect(group.errors[:slug]).not_to be_empty
      end
    end

    it 'strips whitespace and downcases the slug' do
      group = build_group(' MAR-Projects ')
      expect(group.slug).to eq('mar-projects')
      expect(group).to be_valid
    end

    it 'accepts a slug of exactly 100 characters' do
      expect(build_group('a' * 100)).to be_valid
    end

    it 'normalizes blank slugs to nil' do
      expect(build_group('').slug).to be_nil
      expect(build_group('  ').slug).to be_nil
    end

    it 'allows several groups in one data source to have no slug' do
      create(:hmis_project_group, data_source: hmis_ds, slug: '')
      expect(build_group('')).to be_valid
    end

    context 'when another group has the slug' do
      let!(:existing) { create(:hmis_project_group, data_source: hmis_ds, slug: 'mar') }

      it 'is invalid in the same data source' do
        group = build_group('mar')
        expect(group).not_to be_valid
        expect(group.errors[:slug]).to include('has already been taken')
      end

      it 'is valid in a different data source' do
        other_ds = create(:hmis_data_source)
        expect(build_group('mar', data_source: other_ds)).to be_valid
      end

      it 'is valid when the other group is soft-deleted' do
        existing.destroy!
        replacement = build_group('mar')
        expect(replacement.save!).to be true
        expect(described_class.where(slug: 'mar').pluck(:id)).to eq([replacement.id])
      end

      it 'does not conflict with itself on update' do
        existing.name = 'Renamed'
        expect(existing).to be_valid
      end
    end
  end

  describe 'name uniqueness' do
    let!(:existing) { create(:hmis_project_group, data_source: hmis_ds, name: 'Shared') }

    it 'is invalid when another group in the data source has the name' do
      group = build(:hmis_project_group, data_source: hmis_ds, name: 'Shared')

      expect(group).not_to be_valid
      expect(group.errors[:name]).to eq(['has already been taken'])
    end

    it 'is valid when the group with the name is in a different data source' do
      expect(build(:hmis_project_group, data_source: create(:hmis_data_source), name: 'Shared')).to be_valid
    end

    it 'is valid when the group with the name is soft-deleted' do
      existing.destroy!

      expect(build(:hmis_project_group, data_source: hmis_ds, name: 'Shared')).to be_valid
    end
  end

  describe 'form references' do
    let!(:group) { create(:hmis_project_group, data_source: hmis_ds, slug: 'mar') }
    let(:rule_item) do
      { 'type' => 'STRING', 'link_id' => 'q1', 'text' => 'Q', 'custom_rule' => { 'variable' => 'projectGroups', 'operator' => 'INCLUDE', 'value' => 'mar' } }
    end
    let(:unrelated_item) do
      { 'type' => 'STRING', 'link_id' => 'q1', 'text' => 'Q', 'custom_rule' => { 'variable' => 'projectGroups', 'operator' => 'INCLUDE', 'value' => 'other' } }
    end

    def create_form(status:, data_source: hmis_ds, items: [rule_item], identifier: nil)
      attrs = { data_source: data_source, status: status, definition: { 'item' => items } }
      attrs[:identifier] = identifier if identifier
      create(:hmis_form_definition, **attrs)
    end

    describe '#referencing_form_definitions' do
      it 'returns draft and published definitions that reference the slug, in this data source only' do
        draft = create_form(status: Hmis::Form::Definition::DRAFT)
        published = create_form(status: Hmis::Form::Definition::PUBLISHED)
        create_form(status: Hmis::Form::Definition::RETIRED)
        create_form(status: Hmis::Form::Definition::PUBLISHED, data_source: create(:hmis_data_source))
        create_form(status: Hmis::Form::Definition::PUBLISHED, items: [unrelated_item])

        expect(group.referencing_form_definitions).to contain_exactly(draft, published)
      end

      it 'does not match a slug that only appears as part of a longer slug' do
        create_form(status: Hmis::Form::Definition::PUBLISHED, items: [rule_item.merge('custom_rule' => rule_item['custom_rule'].merge('value' => 'mar-extra'))])

        expect(group.referencing_form_definitions).to be_empty
      end
    end

    describe 'changing the slug' do
      it 'is invalid when a draft definition references the slug, and names the form' do
        form = create_form(status: Hmis::Form::Definition::DRAFT)

        group.slug = 'mar2'

        expect(group).not_to be_valid
        expect(group.errors[:slug].join).to include(form.identifier)
      end

      it 'is invalid when a published definition references the slug' do
        create_form(status: Hmis::Form::Definition::PUBLISHED)

        group.slug = 'mar2'

        expect(group).not_to be_valid
      end

      it 'is invalid when clearing the slug' do
        create_form(status: Hmis::Form::Definition::PUBLISHED)

        group.slug = ''

        expect(group).not_to be_valid
      end

      it 'is valid when only a retired definition references the slug' do
        create_form(status: Hmis::Form::Definition::RETIRED)

        group.slug = 'mar2'

        expect(group).to be_valid
      end

      it 'is valid when only a definition in another data source references the slug' do
        create_form(status: Hmis::Form::Definition::PUBLISHED, data_source: create(:hmis_data_source))

        group.slug = 'mar2'

        expect(group).to be_valid
      end

      it 'allows changing other attributes while the slug is referenced' do
        create_form(status: Hmis::Form::Definition::PUBLISHED)

        group.name = 'Renamed'

        expect(group.save).to be true
      end

      it 'allows setting a slug on a group that had none' do
        create_form(status: Hmis::Form::Definition::PUBLISHED, items: [unrelated_item.merge('custom_rule' => unrelated_item['custom_rule'].merge('value' => 'new-slug'))])
        no_slug = create(:hmis_project_group, data_source: hmis_ds)

        no_slug.slug = 'new-slug'

        expect(no_slug).to be_valid
      end
    end

    describe 'destroying' do
      it 'is blocked while a definition references the slug' do
        form = create_form(status: Hmis::Form::Definition::PUBLISHED)

        expect(group.destroy).to be false
        expect(group.errors[:base].join).to include(form.identifier)
        expect(described_class.exists?(group.id)).to be true
      end

      it 'succeeds when no active definition references the slug' do
        create_form(status: Hmis::Form::Definition::RETIRED)

        expect(group.destroy).to be_truthy
        expect(described_class.exists?(group.id)).to be false
      end
    end
  end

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

  describe 'deleting a group used by form rules' do
    let!(:group) { create(:hmis_project_group, data_source: hmis_ds) }
    let!(:other_group) { create(:hmis_project_group, data_source: hmis_ds) }
    let!(:form) { create(:hmis_form_definition, data_source: hmis_ds) }

    it 'is blocked while an active rule targets the group' do
      create(:hmis_form_instance, definition: form, entity: group, data_source: hmis_ds, active: true)

      expect(group.destroy).to be false
      expect(group.errors.full_messages).to include('Cannot delete project group used by an active form rule')
      expect(described_class.find(group.id).deleted_at).to be_nil
    end

    it 'ignores active rules on a project or organization whose id equals the group id' do
      shared_id = [Hmis::Hud::Project, Hmis::Hud::Organization, described_class].map { |m| m.with_deleted.maximum(:id).to_i }.max + 1
      colliding_group = create(:hmis_project_group, id: shared_id, data_source: hmis_ds)
      project = create(:hmis_hud_project, id: shared_id, data_source: hmis_ds, organization: o1)
      organization = create(:hmis_hud_organization, id: shared_id, data_source: hmis_ds)
      create(:hmis_form_instance, definition: form, entity: project, data_source: hmis_ds, active: true)
      create(:hmis_form_instance, definition: form, entity: organization, data_source: hmis_ds, active: true)

      expect(colliding_group.destroy).to be_truthy
      expect(described_class.find_by(id: shared_id)).to be_nil
    end

    it 'succeeds when the only rule on the group is inactive' do
      create(:hmis_form_instance, definition: form, entity: group, data_source: hmis_ds, active: false)
      create(:hmis_form_instance, definition: form, entity: other_group, data_source: hmis_ds, active: true)

      expect(group.destroy).to be_truthy
      expect(described_class.find_by(id: group.id)).to be_nil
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
