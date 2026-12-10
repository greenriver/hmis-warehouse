###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

module GrdaWarehouse
  # Tracks the history of client record splits in the HMIS warehouse.
  # When a client record is split, this model maintains the relationship between
  # the original (source) client and the new (destination) client.
  #
  # This is used to:
  # - Prevent re-merging of previously split clients
  # - Track which client records were split from each other
  # - Maintain an audit trail of client record splits
  #
  # @example Creating a split history record
  #   GrdaWarehouse::ClientSplitHistory.create(
  #     split_from: original_client.id, # The id of the current destination client for the source being moved
  #     split_into: new_client.id, # The new destination client
  #     split_by_user_id: current_user.id, # The user who ran the split (the impersonated user, when impersonating)
  #   )
  #
  # @see GrdaWarehouse::Hud::Client#split
  # @see GrdaWarehouse::Tasks::IdentifyDuplicates
  class ClientSplitHistory < GrdaWarehouseBase
    belongs_to :destination_client, class_name: 'GrdaWarehouse::Hud::Client', primary_key: :id, foreign_key: :split_into, optional: true
    belongs_to :source_client, class_name: 'GrdaWarehouse::Hud::Client', primary_key: :id, foreign_key: :split_from, optional: true
    # Cross-database (users live in the primary DB): preload only, never joins.
    # Nil when the user has been soft-deleted.
    belongs_to :split_by_user, class_name: '::User', foreign_key: :split_by_user_id, optional: true
  end
end
