###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

class AddProjectGroupSlugsToHmisFormProcessors < ActiveRecord::Migration[8.1]
  def change
    add_column :hmis_form_processors, :project_group_slugs, :string, array: true, if_not_exists: true
  end
end
