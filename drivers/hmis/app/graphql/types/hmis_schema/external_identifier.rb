###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

module Types
  class HmisSchema::ExternalIdentifier < Types::BaseObject
    description 'External Identifier'
    field :id, ID, 'API ID, not the actual identifier value', null: false
    field :identifier, ID, 'The identifier value', null: true
    field :url, String, null: true
    field :label, String, null: false
    field :type, HmisSchema::Enums::ExternalIdentifierType, null: false

    # Object is a hash with keys matching the field names

    # Configured types include the namespace, since two of them can hold the same value
    def id
      [object[:type], *object[:namespace], object[:identifier]].join(':')
    end
    alias activity_log_object_identity id
  end
end
