###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

class AddDefinitionIdIndexToHmisFormProcessors < ActiveRecord::Migration[8.1]
  def change
    # Staging and production build this index concurrently, outside the deploy, via the
    # :hmis_form_processor_definition_index TaskQueue task
    # (Hmis::Form::FormProcessor.ensure_definition_id_index!). Keep the definitions in sync.
    return unless Rails.env.local?

    safety_assured do
      add_index(
        :hmis_form_processors,
        [:definition_id, :id],
        name: :index_hmis_form_processors_on_definition_id_and_id,
        if_not_exists: true,
      )
    end
  end
end
