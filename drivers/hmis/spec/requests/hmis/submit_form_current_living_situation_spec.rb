###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'
require_relative 'login_and_permissions'
require_relative '../../support/hmis_base_setup'
require_relative '../../support/submit_form_spec_helpers'
require_relative '../../support/shared_examples/submit_form'

RSpec.describe 'SubmitForm for CurrentLivingSituation', type: :request do
  include_context 'hmis base setup'
  include_context 'hmis json forms seed'

  let!(:access_control) { create_access_control(hmis_user, ds1) }
  before(:each) { hmis_login(user) }

  let!(:e1) { create :hmis_hud_enrollment, data_source: ds1, project: p1, client: c1, user: u1, entry_date: '2000-01-01' }
  let!(:cls1) { create :hmis_current_living_situation, data_source: ds1, client: c1, enrollment: e1, user: u1 }

  let(:definition) { Hmis::Form::Definition.find_by(role: :CURRENT_LIVING_SITUATION, data_source: ds1) }
  let(:hud_values) do
    {
      'informationDate' => '2023-07-27',
      'currentLivingSituation' => 'FOSTER_CARE_HOME_OR_FOSTER_CARE_GROUP_HOME',
      'clsSubsidyType' => '_HIDDEN',
      'leaveSituation14Days' => 'YES',
      'subsequentResidence' => 'NO',
      'resourcesToObtain' => 'CLIENT_PREFERS_NOT_TO_ANSWER',
      'leaseOwn60Day' => 'CLIENT_DOESN_T_KNOW',
      'movedTwoOrMore' => 'YES',
      'locationDetails' => 'test',
    }.stringify_keys
  end
  let(:input) do
    {
      form_definition_id: definition.id,
      hud_values: hud_values,
      values: hud_values_to_values_by_link_id(hud_values),
      enrollment_id: e1.id,
      confirmed: true,
    }
  end

  it_behaves_like 'submit form marks enrollment for re-processing' do
    let(:enrollment) { e1 }
  end
  it_behaves_like 'submit form updates HUD User on record'

  it 'saves a new current living situation' do
    record, = submit_form(input)
    current_living_situation = Hmis::Hud::CurrentLivingSituation.find(record['id'])
    expect(current_living_situation.information_date).to eq(Date.parse('2023-07-27'))
    expect(current_living_situation.current_living_situation).to eq(215) # FOSTER_CARE_HOME_OR_FOSTER_CARE_GROUP_HOME from COMPLETE_VALUES
    expect(current_living_situation.cls_subsidy_type).to be_nil
    expect(current_living_situation.leave_situation14_days).to eq(1)
  end

  it 'persists submitted form values to the existing current living situation' do
    expect do
      submit_form(input.merge(record_id: cls1.id))
      cls1.reload
    end.to change(cls1, :current_living_situation).to(215) # FOSTER_CARE_HOME_OR_FOSTER_CARE_GROUP_HOME from COMPLETE_VALUES
  end

  context 'when the project is in a project group' do
    let!(:alpha) { create(:hmis_project_group, data_source: ds1, slug: 'alpha', with_projects: [p1]) }

    it 'creates the form processor with the project group slugs in its first version' do
      record, = submit_form(input)

      processor = Hmis::Hud::CurrentLivingSituation.find(record['id']).form_processor
      expect(processor.project_group_slugs).to eq(['alpha'])
      expect(processor.versions.map(&:event)).to eq(['create'])
    end

    it 'replaces the slugs when the record is submitted again after the project changes groups' do
      submit_form(input.merge(record_id: cls1.id))
      processor = cls1.reload.form_processor
      alpha.projects.delete(p1)
      create(:hmis_project_group, data_source: ds1, slug: 'beta', with_projects: [p1])

      expect { submit_form(input.merge(record_id: cls1.id)) }.
        to change { processor.reload.project_group_slugs }.from(['alpha']).to(['beta'])
    end

    it 'keeps the stored slugs when a later submission fails validation' do
      submit_form(input.merge(record_id: cls1.id))
      processor = cls1.reload.form_processor
      alpha.projects.delete(p1)

      invalid_values = hud_values.merge('informationDate' => nil)
      invalid_input = input.merge(record_id: cls1.id, hud_values: invalid_values, values: hud_values_to_values_by_link_id(invalid_values))

      expect_validation_error(invalid_input, exact: false, attribute: 'informationDate', type: 'required')
      expect(processor.reload.project_group_slugs).to eq(['alpha'])
    end
  end

  context 'when user lacks can_edit_enrollments permission' do
    before { remove_permissions(access_control, :can_edit_enrollments) }

    it 'returns access denied' do
      expect_gql_error submit_form(input, expect_raise: true), message: /not authorized/
    end
  end
end

RSpec.configure do |c|
  c.include GraphqlHelpers
  c.include FormHelpers
  c.include SubmitFormSpecHelpers
end
