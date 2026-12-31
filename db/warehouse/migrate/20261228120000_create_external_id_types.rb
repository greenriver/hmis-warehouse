###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

class CreateExternalIdTypes < ActiveRecord::Migration[8.1]
  def change
    create_table :external_id_types do |t|
      t.string :namespace, null: false, index: { unique: true }
      t.references :data_source, null: false, foreign_key: true
      t.string :label, null: false
      t.string :url_template
      t.integer :position, null: false
      t.timestamps
    end
  end
end
