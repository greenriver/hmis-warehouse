###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

class AddSlugToHmisProjectGroups < ActiveRecord::Migration[8.1]
  def change
    add_column :hmis_project_groups, :slug, :string

    # hmis_project_groups has at most a few hundred rows, so a short write lock is acceptable.
    safety_assured do
      add_index(
        :hmis_project_groups,
        [:data_source_id, :slug],
        unique: true,
        where: 'deleted_at IS NULL AND slug IS NOT NULL',
        name: 'uidx_hmis_project_groups_on_data_source_and_slug',
      )
    end
  end
end
