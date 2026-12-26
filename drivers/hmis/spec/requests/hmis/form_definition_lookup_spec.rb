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
  let(:c1) { create :hmis_hud_client, data_source: ds1, user: u1 }
  let!(:e1) { create :hmis_hud_enrollment, data_source: ds1, project: p1, client: c1, user: u1 }

  before(:each) do
    hmis_login(user)
  end

  # cruft: there is another data source that also has seeded forms, which should be ignored
  let!(:ds2) do
    ds = create(:hmis_data_source)
    HmisUtil::ServiceTypes.seed_hud_service_types(ds.id)
    HmisUtil::JsonForms.seed_all(data_source_id: ds.id)
    ds
  end

  describe 'Form definition lookup for record-editing' do
    # apply project form definition to p1
    let(:default_project_form) { Hmis::Form::Definition.managed_in_version_control.in_data_source(ds1.id).find_by!(role: :PROJECT) }
    let!(:instance) { create(:hmis_form_instance, system: true, entity: nil, definition: default_project_form) }

    let(:query) do
      <<~GRAPHQL
        query recordFormDefinition($projectId: ID, $role: RecordFormRole!) {
          recordFormDefinition(projectId: $projectId, role: $role) {
            #{form_definition_fragment}
          }
        }
      GRAPHQL
    end

    it 'should find default definition by role' do
      role = :PROJECT
      response, result = post_graphql({ project_id: p1.id.to_s, role: role }) { query }

      aggregate_failures 'checking response' do
        expect(response.status).to eq(200), result.inspect
        form_definition = result.dig('data', 'recordFormDefinition')
        expect(form_definition).to be_present
        expect(form_definition['role']).to eq(role.to_s)
        expect(form_definition['id']).to eq(default_project_form.id.to_s)
      end
    end
  end

  describe 'Assessment definition lookup' do
    let(:query) do
      <<~GRAPHQL
        query GetAssessmentFormDefinition($projectId: ID!, $role: AssessmentRole, $assessmentDate: ISO8601Date) {
          assessmentFormDefinition(projectId: $projectId, role: $role, assessmentDate: $assessmentDate) {
            #{form_definition_fragment}
          }
        }
      GRAPHQL
    end

    it 'should find default definition by assessment role' do
      role = :INTAKE
      response, result = post_graphql({ project_id: p1.id.to_s, role: role }) { query }

      aggregate_failures 'checking response' do
        expect(response.status).to eq(200), result.inspect
        form_definition = result.dig('data', 'assessmentFormDefinition')
        expect(form_definition).to be_present
        expect(form_definition['role']).to eq(role.to_s)
      end
    end
  end

  describe 'Service definition lookup' do
    let(:service_query) do
      <<~GRAPHQL
        query GetServiceFormDefinition($serviceTypeId: ID!, $projectId: ID!) {
          serviceFormDefinition(serviceTypeId: $serviceTypeId, projectId: $projectId) {
            #{form_definition_fragment}
          }
        }
      GRAPHQL
    end
    let(:service_form_definition) do
      Hmis::Form::Definition.in_data_source(ds1.id).where(role: :SERVICE).first
    end

    it 'should find no definitions if there are no service-specific instances' do
      response, result = post_graphql({ project_id: p1.id.to_s, service_type_id: cst1.id.to_s }) { service_query }
      aggregate_failures 'checking response' do
        expect(response.status).to eq 200
        form_definition = result.dig('data', 'serviceFormDefinition')
        expect(form_definition).to be_nil
      end
    end

    it 'should find definition if there is an instance for it (by project type and service type)' do
      create(
        :hmis_form_instance,
        entity: nil,
        project_type: p1.project_type,
        definition_identifier: service_form_definition.identifier,
        custom_service_type_id: cst1.id,
        data_source: ds1,
      )

      response, result = post_graphql({ project_id: p1.id.to_s, service_type_id: cst1.id.to_s }) { service_query }

      aggregate_failures 'checking response' do
        expect(response.status).to eq 200
        form_definition = result.dig('data', 'serviceFormDefinition')
        expect(form_definition).to be_present
        expect(form_definition['id']).to eq(service_form_definition.id.to_s)
      end
    end

    it 'should find definition if there is an instance for it (by project and service category)' do
      create(
        :hmis_form_instance,
        entity: p1,
        definition_identifier: service_form_definition.identifier,
        custom_service_category_id: csc1.id,
        data_source: ds1,
      )

      response, result = post_graphql({ project_id: p1.id.to_s, service_type_id: cst1.id.to_s }) { service_query }

      aggregate_failures 'checking response' do
        expect(response.status).to eq 200
        form_definition = result.dig('data', 'serviceFormDefinition')
        expect(form_definition).to be_present
        expect(form_definition['id']).to eq(service_form_definition.id.to_s)
      end
    end
  end

  describe 'staticFormDefinition' do
    let(:query) do
      <<~GRAPHQL
        query StaticFormDefinition($role: StaticFormRole!) {
          staticFormDefinition(role: $role) {
            id
            role
          }
        }
      GRAPHQL
    end

    it 'returns the static form definition for the role in the current user data source' do
      role = :FORM_RULE
      expected = Hmis::Form::Definition.in_data_source(ds1.id).with_role(role).sole
      response, result = post_graphql({ role: role.to_s }) { query }

      expect(response.status).to eq(200), result.inspect
      form_definition = result.dig('data', 'staticFormDefinition')
      expect(form_definition).to be_present
      expect(form_definition['id']).to eq(expected.id.to_s)
      expect(form_definition['role']).to eq(role.to_s)
    end
  end

  describe 'Form definition project matches' do
    let(:query) do
      <<~GRAPHQL
        query GetFormProjectMatches($id: ID!, $limit: Int = 25, $offset: Int = 0) {
           formDefinition(id: $id) {
            id
            cacheKey
            projectMatches(limit: $limit, offset: $offset) {
              nodes {
                id
                projectName
                organizationName
                dataCollectedAbout
              }
            }
          }
        }
      GRAPHQL
    end

    let!(:o1) { create :hmis_hud_organization, data_source: ds1 }
    let!(:p1) { create :hmis_hud_project, data_source: ds1, organization: o1 }
    let!(:p2) { create :hmis_hud_project, data_source: ds1, organization: o1 }

    let!(:form) { create :hmis_form_definition, identifier: 'form-def', data_source: ds1 }

    context 'when the user lacks can_configure_data_collection' do
      let!(:access_control) { create_access_control(hmis_user, p1, with_permission: [:can_view_project, :can_view_enrollment_details]) }
      let!(:case_note) { create :hmis_form_definition, identifier: 'test-case-note', role: :CASE_NOTE, data_source: ds1 }
      let!(:case_note_rule) { create :hmis_form_instance, definition: case_note, data_source: ds1, entity: o1, active: true }

      def record_query(selection)
        <<~GRAPHQL
          query recordFormDefinition($projectId: ID, $role: RecordFormRole!) {
            recordFormDefinition(projectId: $projectId, role: $role) {
              id
              #{selection}
            }
          }
        GRAPHQL
      end

      it 'resolves the record form but denies its project matches' do
        variables = { project_id: p1.id.to_s, role: 'CASE_NOTE' }

        response, result = post_graphql(variables) { record_query('') }
        expect(response.status).to eq(200), result.inspect
        expect(result.dig('data', 'recordFormDefinition', 'id')).to eq(case_note.id.to_s)

        expect_access_denied post_graphql(variables) { record_query('projectMatches { nodes { projectName } }') }
      end
    end

    context 'when a project matches more than one rule' do
      # tests Project and Organization cases
      let!(:all_clients) { create :hmis_form_instance, definition: form, entity: o1, active: true, data_collected_about: 'ALL_CLIENTS' }
      let!(:hoh_and_adults) { create :hmis_form_instance, definition: form, entity: p1, active: true, data_collected_about: 'HOH_AND_ADULTS' }

      it 'should return the most specific match per project' do
        response, result = post_graphql(id: form.id) { query }
        expect(response.status).to eq(200), result.inspect
        matches = result.dig('data', 'formDefinition', 'projectMatches', 'nodes')
        expect(matches.size).to eq(2)
        expect(matches).to contain_exactly(
          a_hash_including('projectName' => p1.name, 'dataCollectedAbout' => 'HOH_AND_ADULTS'),
          a_hash_including('projectName' => p2.name, 'dataCollectedAbout' => 'ALL_CLIENTS'),
        )
      end

      it 'should query the db for a limited scope of projects' do
        expect do
          post_graphql(id: form.id) { query }
        end.to make_database_queries(
          matching: /SELECT "Project"\.\* FROM "Project".*"Project"."id" IN \(#{p1.id}\).*"Organization"."id" IN \(#{o1.id}\).*/,
        )
        expect do
          post_graphql(id: form.id) { query }
        end.to make_database_queries(count: 5..15) # should make 10, allow some leeway
      end
    end

    context 'when a rule targets a project group' do
      let!(:group) { create :hmis_project_group, data_source: ds1, with_projects: [p1] }
      let!(:group_rule) { create :hmis_form_instance, definition: form, entity: group, active: true, data_collected_about: 'ALL_CLIENTS' }

      it 'returns projects matched through the group' do
        response, result = post_graphql(id: form.id) { query }
        expect(response.status).to eq(200), result.inspect
        matches = result.dig('data', 'formDefinition', 'projectMatches', 'nodes')
        expect(matches).to contain_exactly(a_hash_including('projectName' => p1.name))
      end

      context 'when the group has several projects' do
        let!(:p3) { create :hmis_hud_project, data_source: ds1, organization: o1 }
        let!(:p4) { create :hmis_hud_project, data_source: ds1, organization: o1 }
        let!(:group) { create :hmis_project_group, data_source: ds1, with_projects: [p1, p2, p3, p4] }

        it 'loads group memberships with one query regardless of how many projects match' do
          expect do
            _response, result = post_graphql(id: form.id) { query }
            expect(result.dig('data', 'formDefinition', 'projectMatches', 'nodes').size).to eq(4), result.inspect
          end.to make_database_queries(matching: /\ASELECT "hmis_project_project_groups"\.\* FROM/, count: 1)
        end
      end

      it 'returns the project at its most recently updated rule when two group rules match' do
        other_group = create :hmis_project_group, data_source: ds1, with_projects: [p1]
        other_rule = create :hmis_form_instance, definition: form, entity: other_group, active: true, data_collected_about: 'HOH_AND_ADULTS'

        [group_rule, other_rule].each do |newest|
          [group_rule, other_rule].each { |rule| rule.update_columns(updated_at: rule == newest ? 1.day.ago : 2.days.ago) }

          response, result = post_graphql(id: form.id) { query }
          expect(response.status).to eq(200), result.inspect
          matches = result.dig('data', 'formDefinition', 'projectMatches', 'nodes')
          expect(matches).to contain_exactly(a_hash_including('projectName' => p1.name, 'dataCollectedAbout' => newest.data_collected_about))
        end
      end

      it 'returns the project once, at its project rule, when a project rule also matches' do
        create :hmis_form_instance, definition: form, entity: p1, active: true, data_collected_about: 'HOH_AND_ADULTS'

        response, result = post_graphql(id: form.id) { query }
        expect(response.status).to eq(200), result.inspect
        matches = result.dig('data', 'formDefinition', 'projectMatches', 'nodes')
        expect(matches).to contain_exactly(a_hash_including('projectName' => p1.name, 'dataCollectedAbout' => 'HOH_AND_ADULTS'))
      end
    end

    context 'when a rule specifies funder' do
      let!(:p3) { create :hmis_hud_project, data_source: ds1, organization: o1, funders: [43] }
      let!(:form2) { create :hmis_form_definition, identifier: 'form-2', data_source: ds1 }
      let!(:funder_instance) { create(:hmis_form_instance, definition: form2, entity: nil, funder: 43) }

      it 'should return the project with this funder' do
        response, result = post_graphql(id: form2.id) { query }
        expect(response.status).to eq(200), result.inspect
        matches = result.dig('data', 'formDefinition', 'projectMatches', 'nodes')
        expect(matches.size).to eq(1)
        expect(matches).to contain_exactly(
          a_hash_including('projectName' => p3.name),
        )
      end
    end

    context 'when a rule specifies only other funder' do
      let!(:county_projects) { create_list(:hmis_hud_project, 2, data_source: ds1, organization: o1) }
      let!(:city_project) { create :hmis_hud_project, data_source: ds1, organization: o1 }
      let!(:other_funder_rule) { create(:hmis_form_instance, definition: form, data_source: ds1, entity: nil, other_funder: 'County Fund') }

      before do
        county_projects.each { |project| create(:hmis_hud_funder, data_source: ds1, project: project, funder: 46, other_funder: 'County Fund') }
        create(:hmis_hud_funder, data_source: ds1, project: city_project, funder: 46, other_funder: 'City Fund')
      end

      it 'returns only projects with that other funder, loading funders in one query' do
        expect do
          response, result = post_graphql(id: form.id) { query }
          expect(response.status).to eq(200), result.inspect
          matches = result.dig('data', 'formDefinition', 'projectMatches', 'nodes')
          expect(matches.map { |match| match['projectName'] }).to match_array(county_projects.map(&:name))
        end.to make_database_queries(matching: /\ASELECT "Funder"\.\* FROM/, count: 1)
      end
    end

    context 'when no rule specifies a funder' do
      let!(:org_rule) { create :hmis_form_instance, definition: form, data_source: ds1, entity: o1 }

      before { [43, 44].each { |funder| create(:hmis_hud_funder, data_source: ds1, project: p1, funder: funder) } }

      it 'returns each project without querying funders' do
        expect do
          response, result = post_graphql(id: form.id) { query }
          expect(response.status).to eq(200), result.inspect
          matches = result.dig('data', 'formDefinition', 'projectMatches', 'nodes')
          expect(matches.map { |match| match['projectName'] }).to contain_exactly(p1.name, p2.name)
        end.not_to make_database_queries(matching: /"Funder"/)
      end
    end

    context 'when a rule specifies project type' do
      let!(:p4) { create :hmis_hud_project, data_source: ds1, organization: o1, project_type: 2 }
      let!(:form3) { create :hmis_form_definition, identifier: 'form-3', data_source: ds1 }
      let!(:project_type_instance) { create(:hmis_form_instance, definition: form3, entity: nil, project_type: 2) }

      it 'should return the project with this funder' do
        response, result = post_graphql(id: form3.id) { query }
        expect(response.status).to eq(200), result.inspect
        matches = result.dig('data', 'formDefinition', 'projectMatches', 'nodes')
        expect(matches.size).to eq(1)
        expect(matches).to contain_exactly(
          a_hash_including('projectName' => p4.name),
        )
      end
    end
  end
end

RSpec.configure do |c|
  c.include GraphqlHelpers
end
