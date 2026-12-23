###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'
require_relative '../../../support/hmis_base_setup'

RSpec.describe Hmis::Form::DefinitionValidator, type: :model do
  def expect_validation_errors(definition:, role: nil, expected_errors: [])
    errors = Hmis::Form::DefinitionValidator.perform(definition, role)

    msgs = errors.map(&:full_message)
    expect(msgs).to contain_exactly(*expected_errors.map { |regex| match(regex) })
    errors
  end

  let!(:data_source) { create(:hmis_data_source) }

  let(:valid_display_item) do
    {
      "link_id": 'display_item',
      "type": 'DISPLAY',
      "text": 'text here',
    }.stringify_keys
  end

  context 'with valid form' do
    let(:definition) do
      { "item": [valid_display_item] }.deep_stringify_keys
    end

    it 'should succeed' do
      expect_validation_errors(definition: definition, expected_errors: [])
    end

    context 'with multi-HMIS' do
      let!(:data_source2) { create(:hmis_data_source) }

      it 'fails if data_source_id is not provided' do
        expect do
          Hmis::Form::DefinitionValidator.perform(definition)
        end.to raise_error(ActiveRecord::SoleRecordExceeded)
      end

      it 'succeeds if data_source_id is provided' do
        errors = Hmis::Form::DefinitionValidator.perform(definition, data_source_id: data_source.id)
        expect(errors).to be_empty
      end

      it 'succeeds even without data_source_id if skip_cded_validation is true' do
        errors = Hmis::Form::DefinitionValidator.perform(definition, skip_cded_validation: true)
        expect(errors).to be_empty
      end
    end
  end

  context 'with invalid json structure' do
    let(:definition) do
      { "item": [{ **valid_display_item, "invalidkey": 'foo' }] }.deep_stringify_keys
    end

    it 'should error' do
      expect_validation_errors(definition: definition, expected_errors: [/invalidkey/])
    end
  end

  context 'required on a GROUP' do
    def group_definition(**group_attrs)
      boolean_child = {
        'link_id' => 'group_checkbox',
        'type' => 'BOOLEAN',
        'text' => 'Checkbox',
      }
      group = {
        'link_id' => 'checkbox_group',
        'type' => 'GROUP',
        'text' => 'Checkbox group',
        'required' => true,
        'item' => [boolean_child],
      }.merge(group_attrs.stringify_keys)

      { 'item' => [group] }
    end

    it 'is allowed on an INPUT_GROUP' do
      definition = group_definition(component: 'INPUT_GROUP')
      expect_validation_errors(definition: definition, expected_errors: [])
    end

    it 'is rejected on a GROUP with no component' do
      expect_validation_errors(definition: group_definition, expected_errors: [/'\/item\/0\/required' is invalid/])
    end

    it 'is rejected on a HORIZONTAL_GROUP' do
      definition = group_definition(component: 'HORIZONTAL_GROUP')
      expect_validation_errors(definition: definition, expected_errors: [/'\/item\/0\/required' is invalid/])
    end
  end

  context 'with duplicated link ID' do
    let(:definition) do
      { "item": [valid_display_item, valid_display_item] }.deep_stringify_keys
    end
    it 'should error' do
      expect_validation_errors(definition: definition, expected_errors: [/Duplicate link ID/])
    end
  end

  context 'with missing Link ID' do
    let(:definition) do
      { "item": [{ **valid_display_item, "link_id": nil }] }.deep_stringify_keys
    end

    it 'should error' do
      expected_errors = [
        /Missing link ID/,
        # LinkID validation creates duplicate generic errors on child elements]
        /is not of type: string/,
        /schema is invalid/,
        /schema is invalid/,
        /schema is invalid/,
      ]
      expect_validation_errors(definition: definition, expected_errors: expected_errors)
    end
  end

  context 'with invalid link ID' do
    let(:definition) do
      { "item": [{ **valid_display_item, "link_id": 'has-hyphens' }] }.deep_stringify_keys
    end

    it 'should error' do
      expected_errors = [
        /does not match pattern/,
        # LinkID validation creates duplicate generic errors on child elements
        /schema is invalid/,
        /schema is invalid/,
        /schema is invalid/,
      ]
      expect_validation_errors(definition: definition, expected_errors: expected_errors)
    end
  end

  context 'with invalid pick list reference' do
    let(:definition) do
      {
        "item": [
          {
            "link_id": 'choice',
            "type": 'CHOICE',
            "text": 'text here',
            "pick_list_reference": 'NotARealPickList',
          },
        ],
      }.deep_stringify_keys
    end
    it 'should error' do
      expect_validation_errors(definition: definition, expected_errors: [/Invalid pick list/])
    end
  end

  context 'condition validation (enable_when and autofill_when)' do
    let(:definition) do
      {
        "item": [
          {
            "link_id": 'item1',
            "text": 'y/n?',
            "type": 'CHOICE',
            "pick_list_options": [
              {
                'code': 'Sure',
                'group_code': 'group 1',
              },
              {
                'code': 'Nope',
                'group_code': 'group 2',
              },
            ],
          },
          {
            "link_id": 'item2',
            "type": 'TEXT',
            "text": 'text here',
            "enable_when": [
              {
                "operator": 'EQUAL',
                "question": 'item1',
                "answer_code": 'Sure',
              },
            ],
          },
        ],
      }.deep_stringify_keys
    end

    it 'should succeed with valid answer code' do
      expect_validation_errors(definition: definition, expected_errors: [])
    end

    it 'should error with an invalid answer code' do
      definition['item'][1]['enable_when'][0]['answer_code'] = 'Nooo'
      expect_validation_errors(definition: definition, expected_errors: [/is no longer a valid choice/])
    end

    it 'should succeed with a valid answer group code' do
      definition['item'][1]['enable_when'][0].delete('answer_code')
      definition['item'][1]['enable_when'][0]['answer_group_code'] = 'group 1'
      expect_validation_errors(definition: definition, expected_errors: [])
    end

    it 'should error with an invalid answer group code' do
      definition['item'][1]['enable_when'][0].delete('answer_code')
      definition['item'][1]['enable_when'][0]['answer_group_code'] = 'bad group'
      expect_validation_errors(definition: definition, expected_errors: [/is no longer a valid choice group/])
    end

    it 'should succeed with valid autofill' do
      definition['item'][1].delete('enable_when')
      definition['item'][1]['autofill_values'] = [
        {
          'value_code': 'yes',
          'autofill_when': [
            {
              'question': 'item1',
              'operator': 'EQUAL',
              'answer_code': 'Sure',
            },
          ],
        }.deep_stringify_keys,
      ]
      expect_validation_errors(definition: definition, expected_errors: [])
    end

    it 'should fail with invalid autofill' do
      definition['item'][1].delete('enable_when')
      definition['item'][1]['autofill_values'] = [
        {
          'value_code': 'yes',
          'autofill_when': [
            {
              'question': 'item1',
              'operator': 'EQUAL',
              'answer_code': 'Nooo',
            },
          ],
        }.deep_stringify_keys,
      ]
      expect_validation_errors(definition: definition, expected_errors: [/is no longer a valid choice/])
    end

    it 'succeeds with valid pick_list_reference' do
      definition['item'][0].delete('pick_list_options')
      definition['item'][0]['pick_list_reference'] = 'Race'
      definition['item'][1]['enable_when'][0]['answer_code'] = 'ASIAN'

      expect_validation_errors(definition: definition, expected_errors: [])
    end

    it 'fails with invalid pick_list_reference' do
      definition['item'][0].delete('pick_list_options')
      definition['item'][0]['pick_list_reference'] = 'Race'
      definition['item'][1]['enable_when'][0]['answer_code'] = 'Bad value'

      expect_validation_errors(definition: definition, expected_errors: [/is no longer a valid choice/])
    end
  end

  context 'mutually exclusive attribute validation' do
    let(:definition) do
      {
        # valid definition
        item: [
          {
            link_id: 'string',
            type: 'STRING',
            text: 'string question',
          },
          {
            link_id: 'foo',
            type: 'INTEGER',
            text: 'foo',
            bounds: [
              # valid bounds
              {
                id: 'max-bound',
                severity: 'error',
                type: 'MAX',
                value_number: 10,
              },
            ],
            enable_when: [
              # valid enable_when
              {
                question: 'string',
                operator: 'EQUAL',
                answer_code: 'foo',
              },
            ],
            autofill_values: [
              {
                # valid autofill
                value_number: 10,
                autofill_behavior: 'ANY',
                autofill_when: [
                  {
                    # valid autofill_when
                    question: 'string',
                    operator: 'EQUAL',
                    answer_code: 'bar',
                  },
                ],
              },
            ],
          },
        ],
      }.deep_stringify_keys
    end

    it 'should succeed when valid' do
      expect_validation_errors(definition: definition, expected_errors: [])
    end

    it 'errors on invalid bounds' do
      definition['item'][1]['bounds'][0]['value_local_constant'] = 'localNumericValue'
      expect_validation_errors(definition: definition, expected_errors: [/Bound 1 on Link ID foo must have exactly one of/])
    end
    it 'errors on invalid enable_when source' do
      definition['item'][1]['enable_when'][0]['local_constant'] = 'someLocalConstant'
      expect_validation_errors(definition: definition, expected_errors: [/EnableWhen 1 on Link ID foo must have exactly one of/])
    end
    it 'errors on invalid enable_when answers' do
      definition['item'][1]['enable_when'][0]['answer_boolean'] = false
      expect_validation_errors(definition: definition, expected_errors: [/EnableWhen 1 on Link ID foo must have exactly one of/])
    end
    it 'errors on invalid autofill values' do
      definition['item'][1]['autofill_values'][0]['value_code'] = 'foo'
      expect_validation_errors(definition: definition, expected_errors: [/EnableWhen 1 on Link ID foo must have exactly one of/])
    end
    it 'errors on invalid autofill_when source' do
      definition['item'][1]['autofill_values'][0]['autofill_when'][0]['local_constant'] = 'someLocalConstant'
      expect_validation_errors(definition: definition, expected_errors: [/Autofill 0 condition 1 on Link ID foo must have exactly one of/])
    end
    it 'errors on invalid autofill_when answers' do
      definition['item'][1]['autofill_values'][0]['autofill_when'][0]['answer_boolean'] = false
      expect_validation_errors(definition: definition, expected_errors: [/Autofill 0 condition 1 on Link ID foo must have exactly one of/])
    end
  end

  context 'reference validation' do
    let(:definition) do
      {
        "item": [
          {
            "link_id": 'bool',
            "type": 'BOOLEAN',
            "text": 'yes or no',
          },
          {
            "link_id": 'display_item',
            "type": 'DISPLAY',
            "text": 'text here',
            "hidden": false,
            "enable_behavior": 'ALL',
            "enable_when": [
              {
                "question": 'bool',
                "operator": 'EQUAL',
                "answer_boolean": true,
              },
            ],
          },
        ],
      }.deep_stringify_keys
    end

    it 'should succeed when valid' do
      expect_validation_errors(definition: definition, expected_errors: [])
    end

    it 'should produce errors when invalid' do
      definition['item'][1]['enable_when'][0]['question'] = 'invalidkey' # break the reference
      expect_validation_errors(definition: definition, expected_errors: [/invalidkey/])
    end
  end

  context 'HUD assessment missing required fields' do
    let(:definition) do
      {
        "item": [
          {
            "link_id": 'c3_youth_education_status',
            "type": 'BOOLEAN',
            "text": 'yes or no',
          },
        ],
      }.deep_stringify_keys
    end

    it 'should fail when INTAKE is missing required fields' do
      errors = expect_validation_errors(definition: definition, role: :INTAKE, expected_errors: [/Missing required link IDs/])
      expect(errors.first.full_message).not_to match(/c3_youth_education_status/) # should not include this one, since it was present
    end
  end

  describe 'Validating custom data element definitions' do
    let(:role) { :CUSTOM_ASSESSMENT }
    let!(:cded) { create :hmis_custom_data_element_definition, owner_type: 'Hmis::Hud::CustomAssessment', data_source: data_source }

    context 'with a valid mapping' do
      let(:definition) do
        {
          'item': [
            {
              'type': 'STRING',
              'link_id': 'a_string',
              'text': 'A string',
              'mapping': { 'custom_field_key': cded.key },
            },
          ],
        }
      end

      it 'should pass' do
        expect_validation_errors(definition: definition, role: role, expected_errors: [])
      end

      it 'should pass with CDED tied to HUD Service' do
        role = :SERVICE
        create(:hmis_custom_data_element_definition, owner_type: 'Hmis::Hud::Service', key: cded.key, data_source: data_source)
        expect_validation_errors(definition: definition, role: role, expected_errors: [])
      end

      it 'should pass with CDED tied to Custom Service' do
        role = :SERVICE
        create(:hmis_custom_data_element_definition, owner_type: 'Hmis::Hud::CustomService', key: cded.key, data_source: data_source)
        expect_validation_errors(definition: definition, role: role, expected_errors: [])
      end
    end

    it 'should fail when the CDED key does not exist' do
      definition = {
        'item': [
          {
            'type': 'STRING',
            'link_id': 'a_string',
            'text': 'A string',
            'mapping': { 'custom_field_key': 'invalid_key' },
          },
        ],
      }.deep_stringify_keys

      expect do
        described_class.perform(definition, role)
      end.to raise_error(/CDED does not exist/)
    end

    it 'should fail when the CDED key exists but is associated with the wrong owner type for this form role' do
      role = :SERVICE
      definition = {
        'item': [
          {
            'type': 'STRING',
            'link_id': 'a_string',
            'text': 'A string',
            'mapping': { 'custom_field_key': cded.key },
          },
        ],
      }.deep_stringify_keys

      expect do
        described_class.perform(definition, role)
      end.to raise_error(/CDED does not exist/)
    end

    it 'should fail if the CDED field type is incompatible with the item type' do
      definition = {
        'item': [
          {
            'type': 'BOOLEAN',
            'link_id': 'a_bool',
            'text': 'A boolean',
            'mapping': { 'custom_field_key': cded.key },
          },
        ],
      }.deep_stringify_keys

      expect do
        described_class.perform(definition, role)
      end.to raise_error("Item a_bool has type BOOLEAN, but its custom field key #{cded.key} has an incompatible type string")
    end
  end

  describe 'projectGroups rules' do
    let!(:group) { create(:hmis_project_group, data_source: data_source, slug: 'mar') }
    let(:rule) { { 'variable' => 'projectGroups', 'operator' => 'INCLUDE', 'value' => 'mar' } }

    def definition_with(custom_rule)
      { 'item' => [{ 'link_id' => 'q1', 'type' => 'DISPLAY', 'text' => 't', 'custom_rule' => custom_rule }] }
    end

    def errors_for(definition, ds_id: data_source.id)
      described_class.perform(definition, data_source_id: ds_id, skip_cded_validation: true).map(&:full_message)
    end

    it 'accepts a slug that belongs to a group in the data source' do
      expect(errors_for(definition_with(rule))).to be_empty
    end

    it 'accepts a slug nested in an ALL rule' do
      nested = { 'operator' => 'ALL', 'parts' => [rule, { 'variable' => 'projectType', 'operator' => 'EQUAL', 'value' => 1 }] }
      expect(errors_for(definition_with(nested))).to be_empty
    end

    it 'reports an unknown slug' do
      unknown = rule.merge('value' => 'nope')
      expect(errors_for(definition_with(unknown))).to eq(["Item 'q1' references unknown project group 'nope'"])
    end

    it 'reports a slug that only belongs to a soft-deleted group' do
      group.destroy!
      expect(errors_for(definition_with(rule))).to eq(["Item 'q1' references unknown project group 'mar'"])
    end

    it 'reports a slug that only belongs to a group in another data source' do
      other_ds = create(:hmis_data_source)
      create(:hmis_project_group, data_source: other_ds, slug: 'elsewhere')
      expect(errors_for(definition_with(rule.merge('value' => 'elsewhere')))).to eq(["Item 'q1' references unknown project group 'elsewhere'"])
    end

    it 'does not query for slugs when the definition has no references' do
      expect(errors_for({ 'item' => [{ 'link_id' => 'q1', 'type' => 'DISPLAY', 'text' => 't' }] })).to be_empty
    end

    it 'reports that references cannot be checked when no data source is available' do
      errors = described_class.perform(definition_with(rule), skip_cded_validation: true).map(&:full_message)
      expect(errors).to eq(['Cannot validate project group references without a data source'])
    end
  end
end
