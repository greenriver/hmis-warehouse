###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

# Shared setup for external form specs: test definitions and publishing through PublishExternalFormsJob.
# See docs/features/hmis/hmis-external-forms.md
RSpec.shared_context 'external form publishing' do
  let(:external_form_data_source) { create(:hmis_data_source) }

  # Definition JSON that uses every item type the generator supports
  def all_supported_items_definition
    path = Rails.root.join('drivers/hmis_external_apis/spec/fixtures/external_forms/all_supported_items.json')
    JSON.parse(File.read(path))
  end

  # The definition with an `individual_or_family` radio added, which turns on household handling
  def household_definition(definition = all_supported_items_definition)
    household_item = {
      'type' => 'CHOICE',
      'component' => 'RADIO_BUTTONS',
      'link_id' => 'individual_or_family',
      'text' => 'Are you here alone or with family?',
      'mapping' => { 'custom_field_key' => 'ext_spec_individual_or_family' },
      'pick_list_options' => [
        { 'code' => 'Individual' },
        { 'code' => 'Family' },
      ],
    }
    main_section_items(definition).unshift(household_item)
    definition
  end

  # Remove an item (by link_id) from the main section
  def without_item(definition, link_id)
    main_section_items(definition).reject! { |item| item['link_id'] == link_id }
    definition
  end

  def main_section_items(definition)
    definition['item'].first['item']
  end

  # Wrap a list of items in a section, for small inline definitions
  def definition_with_items(*items)
    {
      'name' => 'Inline test form',
      'item' => [
        {
          'type' => 'GROUP',
          'link_id' => 'inline_section',
          'text' => 'Inline section',
          'item' => items,
        },
      ],
    }
  end

  def set_external_form_config(**config)
    config.each do |key, value|
      property = AppConfigProperty.find_or_initialize_by(key: "external_forms/#{key}")
      property.update!(value: value)
    end
  end

  def create_external_form_definition(definition, **attrs)
    create(
      :hmis_external_form_definition,
      definition: definition,
      data_source: external_form_data_source,
      **attrs,
    )
  end

  # Publish a definition record the way production does
  def publish_external_form(form_definition)
    HmisExternalApis::PublishExternalFormsJob.new.perform(form_definition.id)
  end
end
