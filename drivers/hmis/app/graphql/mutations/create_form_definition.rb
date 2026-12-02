###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

module Mutations
  class CreateFormDefinition < CleanBaseMutation
    argument :input, Types::Admin::FormDefinitionInput, required: true

    field :form_definition, Types::Forms::FormDefinition, null: true

    def resolve(input:)
      errors = HmisErrors::Errors.new
      errors.add(:role, :required) if input.role.blank?
      errors.add(:title, :required) if input.title.blank?
      errors.add(:identifier, :required) if input.identifier.blank?
      non_unique_identifier = Hmis::Form::Definition.
        in_data_source(current_user.hmis_data_source_id).
        where(identifier: input.identifier).
        exists?
      errors.add(:identifier, :invalid, message: 'is not unique. Please choose another identifier.') if non_unique_identifier
      return { errors: errors } if errors.any?

      # Check permission after validation; otherwise the error message may be confusing to a user who does have
      # permission, but filled out the form wrong and didn't provide input.role
      access_denied! unless policy_for(Hmis::Form::Definition, policy_type: :form_definition).can_create?(role: input.role)

      attrs = input.to_attributes
      attrs[:definition] = attrs[:definition] || { item: initial_form_definition_items(attrs[:role]) }

      definition = Hmis::Form::Definition.new(
        version: 0,
        status: Hmis::Form::Definition::DRAFT,
        data_source_id: current_user.hmis_data_source_id,
        **attrs,
      )

      unless definition.valid?
        errors.add_ar_errors(definition.errors&.errors)
        return { errors: errors }
      end

      # validate without `role` to skip HUD requirement validation, since form has no content yet
      validation_errors = Hmis::Form::DefinitionValidator.perform(definition.definition, skip_cded_validation: true)
      return { errors: validation_errors } if validation_errors.any?

      definition.save!
      { form_definition: definition }
    end

    # Basic defaults for some form roles. Future improvements may include:
    # - "locking" fields or attributes that are required, like Assessment Date
    # - allowing the user to choose a template (like "Regular Service" vs "Financial Assistance Service")
    # - managing these "templates" in configuration
    def initial_form_definition_items(role)
      case role.to_sym
      when :SERVICE
        [service_date_provided_item]
      when :CUSTOM_ASSESSMENT
        [section_group(items: [assessment_date_item], num: 1)]
      when :CASE_NOTE
        [case_note_information_date_item, case_note_content_item]
      else
        [{ link_id: 'name', type: 'STRING', text: 'Question Item' }]
      end
    end

    # Case Note forms start with the same Information Date and Note items as the system default case note
    # form (default/records/case_note.json), with two differences: Information Date is required here, matching
    # the required date items seeded for Service and Custom Assessment forms, and the items are not wrapped in
    # a group, so a new form has no unmapped parent group that could hide them.
    #
    # Nothing on the server requires these items. The Form Builder's system-field lock stops non-super-admins
    # from removing or editing them, but not from moving them into a group and hiding that group.
    def case_note_information_date_item
      {
        "type": 'DATE',
        "link_id": 'information_date',
        "text": 'Information Date',
        "required": true,
        "mapping": {
          "field_name": 'informationDate',
        },
        "bounds": [
          {
            # cannot be before entry date
            "id": 'min-info-date',
            "type": 'MIN',
            "value_local_constant": '$entryDate',
          },
          {
            # cannot be in the future
            "id": 'max-info-date',
            "type": 'MAX',
            "value_local_constant": '$today',
          },
        ],
      }
    end

    def case_note_content_item
      {
        "type": 'TEXT',
        "link_id": 'content',
        "text": 'Note',
        "required": true,
        "mapping": {
          "field_name": 'content',
        },
      }
    end

    def section_group(items: [], num: 1)
      {
        "text": "Section #{num}",
        "type": 'GROUP',
        "link_id": "section_#{num}",
        "item": items,
      }
    end

    def service_date_provided_item
      {
        "type": 'DATE',
        "link_id": 'date_provided',
        "text": 'Date Provided',
        "required": true,
        "mapping": {
          "field_name": 'dateProvided',
        },
        "bounds": [
          {
            # cannot be before entry date
            "id": 'min-service-date',
            "type": 'MIN',
            "value_local_constant": '$entryDate',
          },
          {
            # cannot be in the future
            "id": 'max-service-date',
            "type": 'MAX',
            "value_local_constant": '$today',
          },
          {
            # cannot be after exit date
            "id": 'max-service-date-exit-date',
            "type": 'MAX',
            "value_local_constant": '$exitDate',
          },
        ],
      }
    end

    def assessment_date_item
      {
        "type": 'DATE',
        "link_id": 'assessment_date',
        "text": 'Assessment Date',
        "required": true,
        "mapping": {
          "field_name": 'assessmentDate',
        },
        "assessment_date": true,
        "bounds": [
          {
            # cannot be before entry date
            "id": 'min-assmt-date',
            "type": 'MIN',
            "value_local_constant": '$entryDate',
          },
          {
            # cannot be in the future
            "id": 'max-assmt-date',
            "type": 'MAX',
            "value_local_constant": '$today',
          },
          {
            # cannot be after exit date
            "id": 'max-assmt-date-exit',
            "type": 'MAX',
            "value_local_constant": '$exitDate',
          },
        ],
      }
    end
  end
end
