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

RSpec.describe 'SubmitForm for Client', type: :request do
  include_context 'hmis base setup'
  include_context 'hmis json forms seed'

  let!(:access_control) { create_access_control(hmis_user, ds1) }

  before(:each) { hmis_login(user) }

  let(:definition) { Hmis::Form::Definition.find_by(role: :CLIENT, data_source: ds1) }
  let(:hud_values) do
    {
      'names' => [
        {
          "first": 'First',
          "middle": 'Middle',
          "last": 'Last',
          "suffix": 'Sf',
          "nameDataQuality": 'FULL_NAME_REPORTED',
          "use": nil,
          "notes": nil,
          "primary": true,
        },

      ],
      'dob' => '2000-03-29',
      'dobDataQuality' => 'FULL_DOB_REPORTED',
      'ssn' => 'XXXXX1234',
      'ssnDataQuality' => 'APPROXIMATE_OR_PARTIAL_SSN_REPORTED',
      'race' => [
        'WHITE',
        'ASIAN',
      ],
      'gender' => [
        'WOMAN',
        'TRANSGENDER',
      ],
      'pronouns' => [
        'she/her',
      ],
      'veteranStatus' => 'CLIENT_PREFERS_NOT_TO_ANSWER',
      'imageBlobId' => nil,

    }.stringify_keys
  end
  let(:input) do
    {
      form_definition_id: definition.id,
      hud_values: hud_values,
      values: hud_values_to_values_by_link_id(hud_values),
      confirmed: true,
    }
  end

  it_behaves_like 'submit form triggers IdentifyDuplicates job'
  it_behaves_like 'submit form updates HUD User on record'

  it 'saves a new client' do
    record, = submit_form(input)
    client = Hmis::Hud::Client.find(record['id'])
    expect(client.first_name).to eq('First')
    expect(client.last_name).to eq('Last')
    expect(client.dob).to eq(Date.parse('2000-03-29'))
    expect(client.ssn).to eq('XXXXX1234')
  end

  it 'persists submitted form values to the existing client' do
    expect do
      submit_form(input.merge(record_id: c1.id))
      c1.reload
    end.to change(c1, :first_name).to('First').and change(c1, :last_name).to('Last')
  end

  it 'clears project group slugs, because a client has no project' do
    processor = create(:hmis_form_processor, owner: c1, definition: definition, project_group_slugs: ['stale'])

    submit_form(input.merge(record_id: c1.id))

    expect(processor.reload.project_group_slugs).to be_nil
  end

  context 'when user lacks can_edit_clients permission' do
    before { remove_permissions(access_control, :can_edit_clients) }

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
