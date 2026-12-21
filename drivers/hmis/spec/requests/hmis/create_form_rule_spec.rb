###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'
require_relative 'login_and_permissions'
require_relative '../../support/hmis_base_setup'

RSpec.describe 'Create Form Rule Mutation', type: :request do
  include_context 'hmis base setup'

  let!(:access_control) { create_access_control(hmis_user, ds1, with_permission: [:can_configure_data_collection, :can_view_project]) }

  let!(:form_definition) { create(:hmis_form_definition, identifier: 'test-custom-assessment', role: :CUSTOM_ASSESSMENT, status: :published, data_source: ds1) }

  before(:each) do
    hmis_login(user)
  end

  subject(:mutation) do
    <<~GRAPHQL
      mutation CreateFormRule($input: CreateFormRuleInput!) {
        createFormRule(input: $input) {
          formRule {
            id
            definitionId
            definitionRole
            projectId
            projectGroupId
            projectGroupName
            active
          }
          #{error_fields}
        }
      }
    GRAPHQL
  end

  context 'when creating a project-level rule' do
    let(:input) do
      {
        input: {
          definitionId: form_definition.id,
          input: {
            projectId: p1.id,
          },
        },
      }
    end

    it 'creates the form rule' do
      id = nil
      expect do
        response, result = post_graphql(input) { mutation }
        expect(response.status).to eq(200), result.inspect

        form_rule = result.dig('data', 'createFormRule', 'formRule')
        expect(form_rule).to be_present
        expect(form_rule['definitionId']).to eq(form_definition.id.to_s)
        expect(form_rule['definitionRole']).to eq('CUSTOM_ASSESSMENT')
        expect(form_rule['projectId']).to eq(p1.id.to_s)
        expect(form_rule['active']).to eq(true)
        id = form_rule['id']
      end.to change(Hmis::Form::Instance, :count).by(1)

      form_rule = Hmis::Form::Instance.find(id)
      expect(form_rule.definition).to eq(form_definition)
      expect(form_rule.data_source_id).to eq(ds1.id)
    end

    context 'when creating a rule for a CASE_NOTE form' do
      let!(:form_definition) { create(:hmis_form_definition, identifier: 'test-case-note', role: :CASE_NOTE, status: :published, data_source: ds1) }

      it 'creates a rule for the form' do
        expect do
          response, result = post_graphql(input) { mutation }
          expect(response.status).to eq(200), result.inspect

          form_rule = result.dig('data', 'createFormRule', 'formRule')
          expect(form_rule).to be_present
          expect(form_rule['definitionRole']).to eq('CASE_NOTE')
        end.to change(Hmis::Form::Instance, :count).by(1)
      end
    end

    # HUD assessments are the newly configurable roles that carry HUD-compliance risk, so the
    # rules-only persona is asserted against one at the mutation layer, not just in the policy spec.
    context 'when creating a rule for an INTAKE form' do
      let!(:form_definition) { create(:hmis_form_definition, identifier: 'test-intake', role: :INTAKE, status: :published, data_source: ds1) }

      it 'creates a rule for the form' do
        expect do
          response, result = post_graphql(input) { mutation }
          expect(response.status).to eq(200), result.inspect

          form_rule = result.dig('data', 'createFormRule', 'formRule')
          expect(form_rule).to be_present
          expect(form_rule['definitionRole']).to eq('INTAKE')
        end.to change(Hmis::Form::Instance, :count).by(1)
      end
    end
  end

  context 'when creating an organization-level rule' do
    let(:input) do
      {
        input: {
          definitionId: form_definition.id,
          input: {
            organizationId: o1.id,
          },
        },
      }
    end

    it 'creates the form rule' do
      expect do
        response, result = post_graphql(input) { mutation }
        expect(response.status).to eq(200), result.inspect

        form_rule = result.dig('data', 'createFormRule', 'formRule')
        expect(form_rule).to be_present
        expect(form_rule['definitionId']).to eq(form_definition.id.to_s)
        expect(form_rule['projectId']).to be_nil
      end.to change(Hmis::Form::Instance, :count).by(1)
    end
  end

  context 'when creating a project-group rule' do
    let!(:group) { create(:hmis_project_group, data_source: ds1, with_projects: [p1]) }
    let(:group_input) { { projectGroupId: group.id } }
    let(:input) do
      {
        input: {
          definitionId: form_definition.id,
          input: group_input,
        },
      }
    end

    it 'creates the rule targeting the group' do
      id = nil
      expect do
        response, result = post_graphql(input) { mutation }
        expect(response.status).to eq(200), result.inspect

        form_rule = result.dig('data', 'createFormRule', 'formRule')
        expect(form_rule['projectGroupId']).to eq(group.id.to_s)
        expect(form_rule['projectGroupName']).to eq(group.name)
        expect(form_rule['projectId']).to be_nil
        id = form_rule['id']
      end.to change(Hmis::Form::Instance, :count).by(1)

      expect(Hmis::Form::Instance.find(id).entity).to eq(group)
    end

    context 'when the group is in another data source' do
      let!(:other_ds_group) { create(:hmis_project_group, data_source: create(:hmis_data_source)) }
      let(:group_input) { { projectGroupId: other_ds_group.id } }

      it 'does not create the rule' do
        expect do
          expect_gql_error post_graphql(input) { mutation }, message: "Couldn't find Hmis::ProjectGroup"
        end.not_to change(Hmis::Form::Instance, :count)
      end
    end

    context 'when the group id does not exist' do
      let(:group_input) { { projectGroupId: (Hmis::ProjectGroup.maximum(:id) + 1000).to_s } }

      it 'returns the same error as a group in another data source and creates nothing' do
        expect do
          expect_gql_error post_graphql(input) { mutation }, message: "Couldn't find Hmis::ProjectGroup"
        end.not_to change(Hmis::Form::Instance, :count)
      end
    end

    context 'when the group is combined with a project' do
      let(:group_input) { { projectGroupId: group.id, projectId: p1.id } }

      it 'returns a validation error and creates nothing' do
        expect do
          response, result = post_graphql(input) { mutation }
          expect(response.status).to eq(200), result.inspect

          errors = result.dig('data', 'createFormRule', 'errors')
          expect(errors.pluck('fullMessage')).to eq(['A rule can target only one of Project, Organization, or Project Group'])
        end.not_to change(Hmis::Form::Instance, :count)
      end
    end

    context 'when the group is combined with an organization' do
      let(:group_input) { { projectGroupId: group.id, organizationId: o1.id } }

      it 'returns a validation error and creates nothing' do
        expect do
          response, result = post_graphql(input) { mutation }
          expect(response.status).to eq(200), result.inspect

          errors = result.dig('data', 'createFormRule', 'errors')
          expect(errors.pluck('fullMessage')).to eq(['A rule can target only one of Project, Organization, or Project Group'])
        end.not_to change(Hmis::Form::Instance, :count)
      end
    end

    context 'when the group is combined with a project type' do
      let(:group_input) { { projectGroupId: group.id, projectType: 'TH' } }

      it 'returns the model validation error and creates nothing' do
        expect do
          response, result = post_graphql(input) { mutation }
          expect(response.status).to eq(200), result.inspect

          errors = result.dig('data', 'createFormRule', 'errors')
          expect(errors.pluck('fullMessage')).to eq(['Project group rules cannot also specify a project type or funder'])
        end.not_to change(Hmis::Form::Instance, :count)
      end
    end

    context 'without can_configure_data_collection' do
      let!(:access_control) { create_access_control(hmis_user, ds1, without_permission: [:can_configure_data_collection]) }

      it 'raises access denied error and creates nothing' do
        expect do
          expect_access_denied post_graphql(input) { mutation }
        end.not_to change(Hmis::Form::Instance, :count)
      end
    end
  end

  context 'when creating a SERVICE role rule' do
    let!(:service_definition) { create(:hmis_form_definition, identifier: 'test-service', role: :SERVICE, status: :published, data_source: ds1) }
    let!(:service_category) { create(:hmis_custom_service_category, name: 'Test Category', data_source: ds1) }

    let(:input) do
      {
        input: {
          definitionId: service_definition.id,
          input: {
            projectId: p1.id,
            serviceCategoryId: service_category.id,
          },
        },
      }
    end

    it 'creates the form rule' do
      expect do
        response, result = post_graphql(input) { mutation }
        expect(response.status).to eq(200), result.inspect

        form_rule = result.dig('data', 'createFormRule', 'formRule')
        expect(form_rule).to be_present
        expect(form_rule['definitionRole']).to eq('SERVICE')
      end.to change(Hmis::Form::Instance, :count).by(1)
    end

    context 'when no service category or type is provided' do
      let(:input) do
        {
          input: {
            definitionId: service_definition.id,
            input: {
              projectId: p1.id,
            },
          },
        }
      end

      it 'raises a validation error' do
        response, result = post_graphql(input) { mutation }
        expect(response.status).to eq(200), result.inspect

        errors = result.dig('data', 'createFormRule', 'errors')
        expect(errors).to be_present
        expect(errors.first['fullMessage']).to include('service category or service type')
      end
    end
  end

  # Referral roles are not managed in the Forms admin tool, and static admin forms take no rules.
  # These examples grant can_administrate_config so that the denial is attributable to the form role
  # rather than to a missing permission.
  [:REFERRAL, :PROJECT_CONFIG].each do |role|
    context "when creating a rule for the non-configurable #{role} form role" do
      let!(:access_control) { create_access_control(hmis_user, ds1, with_permission: [:can_configure_data_collection, :can_view_project, :can_administrate_config]) }
      let!(:form_definition) { create(:hmis_form_definition, identifier: "test-#{role.to_s.downcase}", role: role, status: :published, data_source: ds1) }
      let(:input) do
        {
          input: {
            definitionId: form_definition.id,
            input: {
              projectId: p1.id,
            },
          },
        }
      end

      it 'raises access denied error even for a super-admin' do
        expect_access_denied post_graphql(input) { mutation }
      end
    end
  end

  context 'without permissions' do
    let!(:access_control) { create_access_control(hmis_user, ds1, without_permission: [:can_configure_data_collection]) }
    let(:input) do
      {
        input: {
          definitionId: form_definition.id,
          input: {
            projectId: p1.id,
          },
        },
      }
    end

    it 'raises access denied error' do
      expect_access_denied post_graphql(input) { mutation }
    end
  end
end
