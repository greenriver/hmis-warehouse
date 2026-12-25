###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

module Mutations
  class CreateFormRule < BaseMutation
    argument :definition_id, ID, required: true
    argument :input, Types::Admin::FormRuleInput, required: true

    field :form_rule, Types::Admin::FormRule, null: true

    def resolve(definition_id:, input:)
      definition = Hmis::Form::Definition.exclude_definition_from_select.find(definition_id)
      access_denied! unless policy_for(definition, policy_type: :form_definition).can_add_form_rule?

      if input.project_group_id.present? && (input.project_id.present? || input.organization_id.present?)
        errors = HmisErrors::Errors.new
        errors.add(:project_group_id, :invalid, full_message: 'Project group rules cannot also specify a project or organization')
        return { errors: errors }
      end

      instance = Hmis::Form::Instance.new(
        definition_identifier: definition.identifier,
        data_source_id: definition.data_source_id,
      )
      instance.assign_attributes(input.to_attributes)

      if instance.valid?
        instance.save!
        { form_rule: instance }
      else
        errors = HmisErrors::Errors.new
        errors.add_ar_errors(instance.errors.errors)
        { errors: errors }
      end
    end
  end
end
