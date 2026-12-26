###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

module Types
  class HmisSchema::KbCategory < Types::BaseObject
    description 'Knowledge base folder that leads to at least one listed entry'
    skip_activity_log

    # object is a Kb::Category

    field :id, ID, null: false, method: :slug, description: 'The folder path'
    field :name, String, null: false
    field :summary, String, null: true
    field :entries, [HmisSchema::KbEntry], null: false, description: 'Listed entries directly in this folder'
    field :subcategories, [HmisSchema::KbCategory], null: false
  end
end
