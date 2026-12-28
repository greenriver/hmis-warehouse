###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Hmis::Form::InstanceProjectMatch, type: :model do
  include_context 'hmis base setup'

  let!(:p2) { create(:hmis_hud_project, data_source: ds1, organization: o1, user: u1) }
  let!(:p3) { create(:hmis_hud_project, data_source: ds1, organization: o1, user: u1) }
  let!(:group) { create(:hmis_project_group, data_source: ds1, with_projects: [p1]) }

  def create_rule(**attrs)
    definition = create(:hmis_form_definition, data_source: ds1, status: :published, role: :UPDATE)
    create(:hmis_form_instance, definition: definition, data_source: ds1, active: true, **attrs)
  end

  describe 'project group rules' do
    let!(:group_rule) { create_rule(entity: group) }

    it 'matches a project in the group at the project_group rank' do
      match = described_class.new(instance: group_rule, project: Hmis::Hud::Project.find(p1.id))

      expect(match).to be_valid
      expect(match.rank).to eq(described_class::MATCH_RANKS['project_group'])
    end

    it 'does not match a project outside the group' do
      match = described_class.new(instance: group_rule, project: Hmis::Hud::Project.find(p2.id))

      expect(match).not_to be_valid
    end

    it 'stops matching once the group is soft-deleted' do
      # destroy is refused while an active rule targets the group
      group.update_column(:deleted_at, Time.current)

      expect(Hmis::Form::Instance.find(group_rule.id).project_match(Hmis::Hud::Project.find(p1.id))).to be_nil
    end

    it 'follows membership refreshed by maintain_projects!' do
      group.update!(inclusion_criteria: { project_ids: [p2.id.to_s] }.to_json)
      Hmis::ProjectGroup.find(group.id).maintain_projects!
      rule = Hmis::Form::Instance.find(group_rule.id)

      expect(rule.project_match(Hmis::Hud::Project.find(p2.id)).rank).to eq(described_class::MATCH_RANKS['project_group'])
      expect(rule.project_match(Hmis::Hud::Project.find(p1.id))).to be_nil
    end
  end

  describe '.detect_best_instance_for_project' do
    # Created from lowest to highest rank so insertion order cannot produce the expected winner.
    let!(:default_rule) { create_rule(entity: nil) }
    let!(:type_rule) { create_rule(entity: nil, project_type: p1.project_type) }
    let!(:org_rule) { create_rule(entity: o1) }
    let!(:group_rule) { create_rule(entity: group) }
    let!(:project_rule) { create_rule(entity: p1) }

    before { expect(p1.project_type).to be_present }

    def best_for_p1
      Hmis::Form::Instance.active.detect_best_instance_for_project(project: Hmis::Hud::Project.find(p1.id))
    end

    it 'ranks project over group over organization over project type over default' do
      picked = [project_rule, group_rule, org_rule, type_rule, default_rule].map do |rule|
        best = best_for_p1
        rule.update!(active: false)
        best
      end

      expect(picked).to eq([project_rule, group_rule, org_rule, type_rule, default_rule])
    end
  end

  describe 'equally ranked rules' do
    let!(:other_group) { create(:hmis_project_group, data_source: ds1, with_projects: [p1]) }
    let!(:lower_id_rule) { create_rule(entity: group) }
    let!(:higher_id_rule) { create_rule(entity: other_group) }
    let!(:enrollment) { create(:hmis_hud_enrollment, data_source: ds1, project: p1) }

    def make_newest(rule)
      [lower_id_rule, higher_id_rule].each { |r| r.update_columns(updated_at: r == rule ? 1.day.ago : 2.days.ago) }
    end

    def best_for_project
      Hmis::Form::Instance.active.detect_best_instance_for_project(project: Hmis::Hud::Project.find(p1.id))
    end

    def best_for_enrollment
      Hmis::Form::Instance.active.detect_best_instance_for_enrollment(enrollment: Hmis::Hud::Enrollment.find(enrollment.id))
    end

    def offered_update_forms
      Hmis::EnrollmentAssessmentEligibilityList.new(enrollment: Hmis::Hud::Enrollment.find(enrollment.id)).
        select { |definition| definition.role.to_s == 'UPDATE' }.
        map(&:identifier)
    end

    it 'picks the most recently updated rule, whichever was created first' do
      [lower_id_rule, higher_id_rule].each do |rule|
        make_newest(rule)

        expect(best_for_project).to eq(rule)
        expect(best_for_enrollment).to eq(rule)
      end
    end

    it 'picks the higher id when the rules were updated at the same time' do
      Hmis::Form::Instance.where(id: [lower_id_rule.id, higher_id_rule.id]).update_all(updated_at: 1.day.ago)

      expect(best_for_project).to eq(higher_id_rule)
      expect(best_for_enrollment).to eq(higher_id_rule)
    end

    it 'offers the same form in the assessment list' do
      [lower_id_rule, higher_id_rule].each do |rule|
        make_newest(rule)

        expect(offered_update_forms).to eq([rule.definition_identifier])
      end
    end

    it 'keeps a better ranked rule ahead of a newer one' do
      project_rule = create_rule(entity: p1)
      project_rule.update_columns(updated_at: 1.year.ago)

      expect(best_for_project).to eq(project_rule)
    end
  end

  describe 'validation' do
    it 'accepts a rule for a group in the same data source' do
      rule = build(:hmis_form_instance, entity: group, data_source: ds1)

      expect(rule).to be_valid
    end

    it 'rejects a rule for a group in another data source' do
      other_group = create(:hmis_project_group, data_source: create(:hmis_data_source))
      rule = build(:hmis_form_instance, entity: other_group, data_source: ds1)

      expect(rule).not_to be_valid
      expect(rule.errors.map { |error| error.options[:full_message] }).to include('Project group must be in the same data source as the rule')
    end

    it 'rejects a group rule that also sets a project type' do
      rule = build(:hmis_form_instance, entity: group, data_source: ds1, project_type: p1.project_type)

      expect(rule).not_to be_valid
      expect(rule.errors.map { |error| error.options[:full_message] }).to include('Project group rules cannot also specify a project type or funder')
    end

    it 'rejects a group rule that also sets a funder' do
      rule = build(:hmis_form_instance, entity: group, data_source: ds1, funder: HudHelper.util.funding_sources.keys.first)

      expect(rule).not_to be_valid
      expect(rule.errors.map { |error| error.options[:full_message] }).to include('Project group rules cannot also specify a project type or funder')
    end

    it 'rejects a group rule that also sets an other funder' do
      rule = build(:hmis_form_instance, entity: group, data_source: ds1, other_funder: 'Local fund')

      expect(rule).not_to be_valid
      expect(rule.errors.map { |error| error.options[:full_message] }).to include('Project group rules cannot also specify a project type or funder')
    end
  end
end
