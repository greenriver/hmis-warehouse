###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'
require_relative 'login_and_permissions'
require_relative '../../support/hmis_base_setup'

RSpec.describe Hmis::GraphqlController, type: :request do
  include_context 'hmis base setup'
  include_context 'hmis json forms seed'

  let!(:access_control) { create_access_control(hmis_user, ds1) }

  let!(:assessment) { create :hmis_form_definition, identifier: 'test-custom-assessment', role: :CUSTOM_ASSESSMENT, data_source: ds1 }
  let!(:assessment_rule) { create :hmis_form_instance, definition_identifier: 'test-custom-assessment', entity: p1, active: true, data_source: ds1 }
  let!(:inactive_rule) { create :hmis_form_instance, definition_identifier: 'test-custom-assessment', active: false, data_source: ds1 }

  before(:each) do
    hmis_login(user)
  end

  describe 'When requesting form rules' do
    let(:query) do
      <<~GRAPHQL
        query GetFormRules(
          $id: ID!
          $limit: Int = 25
          $offset: Int = 0
          $filters: FormRuleFilterOptions
          $sortOrder: FormRuleSortOption
        ) {
          formDefinition(id: $id) {
            id
            cacheKey
            formRules(
              limit: $limit
              offset: $offset
              filters: $filters
              sortOrder: $sortOrder
            ) {
              offset
              limit
              nodesCount
              nodes {
                #{scalar_fields(Types::Admin::FormRule)}
              }
            }
          }
        }
      GRAPHQL
    end

    def query_form_rules(id:, filters: nil, limit: 25)
      response, result = post_graphql(id: id, filters: filters, limit: limit) { query }
      expect(response.status).to eq(200), result.inspect
      result.dig('data', 'formDefinition', 'formRules', 'nodes')
    end

    it 'should return all custom form rules for a definition' do
      rules = query_form_rules(id: assessment.id)
      expect(rules.count).to eq(2)
    end

    it 'should return all seeded form rules for a hud service' do
      service_definition = Hmis::Form::Definition.in_data_source(ds1).with_role(:SERVICE).first
      rules = query_form_rules(id: service_definition.id)
      expect(rules.count).to be >= 10
    end

    it 'should filter form rules' do
      rules = query_form_rules(id: assessment.id, filters: { activeStatus: [:ACTIVE] })
      expect(rules.count).to eq(1)
      expect(rules.pluck('id')).not_to include(inactive_rule.id.to_s)
    end

    # A community admin has can_configure_data_collection but neither can_manage_forms nor
    # can_administrate_config. They can open any configurable form to manage its rules, including
    # HUD assessments, whose content they still cannot edit.
    context 'when the user can configure form rules but not manage form content' do
      let!(:access_control) { create_access_control(hmis_user, ds1, with_permission: [:can_configure_data_collection]) }
      let!(:intake) { create :hmis_form_definition, identifier: 'test-intake', role: :INTAKE, data_source: ds1 }
      let!(:intake_rule) { create :hmis_form_instance, definition_identifier: 'test-intake', entity: p1, active: true, data_source: ds1 }

      it 'resolves a HUD assessment form and its rules' do
        response, result = post_graphql(id: intake.id) { query }
        expect(response.status).to eq(200), result.inspect

        definition = result.dig('data', 'formDefinition')
        expect(definition).to be_present
        expect(definition['id']).to eq(intake.id.to_s)
        expect(definition.dig('formRules', 'nodes').pluck('id')).to contain_exactly(intake_rule.id.to_s)
      end
    end

    context 'when a rule targets a project group' do
      let!(:group) { create(:hmis_project_group, data_source: ds1, with_projects: [p1]) }
      let!(:group_rule) { create :hmis_form_instance, definition_identifier: 'test-custom-assessment', entity: group, active: true, data_source: ds1 }
      let!(:access_control) { create_access_control(hmis_user, ds1, with_permission: [:can_configure_data_collection]) }

      def group_rule_node
        query_form_rules(id: assessment.id).find { |r| r['id'] == group_rule.id.to_s }
      end

      it 'returns the group id and name and no project id' do
        node = group_rule_node
        expect(node).to include('projectGroupId' => group.id.to_s, 'projectGroupName' => group.name, 'projectId' => nil)
      end

      it 'still returns the group name after the group is deleted' do
        group_rule.update!(active: false)
        group.destroy

        expect(Hmis::ProjectGroup.with_deleted.find(group.id).deleted_at).to be_present
        expect(group_rule_node['projectGroupName']).to eq(group.name)
      end

      it 'does not resolve a group in another data source' do
        other_ds_group = create(:hmis_project_group, data_source: create(:hmis_data_source))
        group_rule.update_columns(entity_id: other_ds_group.id)

        node = group_rule_node
        expect(node['projectGroupName']).to be_nil
      end

      context 'when the user reads the rule through a record form definition without can_configure_data_collection' do
        let!(:access_control) { create_access_control(hmis_user, ds1, with_permission: [:can_view_project, :can_view_enrollment_details]) }
        let!(:case_note) { create :hmis_form_definition, identifier: 'test-case-note', role: :CASE_NOTE, data_source: ds1 }
        let!(:case_note_rule) { create :hmis_form_instance, definition_identifier: 'test-case-note', entity: group, active: true, data_source: ds1 }
        let(:record_query) do
          <<~GRAPHQL
            query recordFormDefinition($projectId: ID, $role: RecordFormRole!) {
              recordFormDefinition(projectId: $projectId, role: $role) {
                formRules {
                  nodes {
                    id
                    projectGroupId
                    projectGroupName
                  }
                }
              }
            }
          GRAPHQL
        end

        it 'returns nil for the group id and name while the group exists' do
          response, result = post_graphql(project_id: p1.id.to_s, role: 'CASE_NOTE') { record_query }
          expect(response.status).to eq(200), result.inspect

          nodes = result.dig('data', 'recordFormDefinition', 'formRules', 'nodes')
          expect(nodes).to contain_exactly(
            { 'id' => case_note_rule.id.to_s, 'projectGroupId' => nil, 'projectGroupName' => nil },
          )
        end
      end
    end

    context 'when there are many form rules' do
      before do
        50.times do
          project = create(:hmis_hud_project, data_source: ds1, organization: o1)
          create(:hmis_form_instance, definition_identifier: 'test-custom-assessment', entity: project, data_source: ds1, active: true)
        end
        50.times do
          organization = create(:hmis_hud_organization, data_source: ds1)
          create(:hmis_form_instance, definition_identifier: 'test-custom-assessment', entity: organization, data_source: ds1, active: true)
        end
      end

      it 'avoids n+1' do
        expect do
          rules = query_form_rules(id: assessment.id, limit: 100)
          expect(rules.count).to eq(100)
        end.to make_database_queries(count: 10..20)
      end
    end
  end
end

RSpec.configure do |c|
  c.include GraphqlHelpers
end
