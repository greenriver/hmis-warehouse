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

    # Fill in split_by_user_id for splits recorded before the column existed, using the
    # paper_trail create version of the split-off client. Rows with no usable version stay nil.
    # Idempotent: only touches rows where split_by_user_id is nil.
    # Run by the :backfill_client_split_history_split_by_user TaskQueue task.
    def self.backfill_split_by_user_id!
      where(split_by_user_id: nil).find_each do |split|
        version = split_into_create_version(split)
        next unless version

        user_id = split_by_user_id_from(version)
        next unless user_id

        split.update_columns(split_by_user_id: user_id)
      end
    end

    private_class_method def self.split_into_create_version(split)
      GrdaWarehouse::Version.
        where(
          item_type: GrdaWarehouse::Hud::Client.polymorphic_name,
          item_id: split.split_into,
          event: 'create',
        ).
        order(:id).
        first
    end

    # Prefer the current (impersonated) user recorded in whodunnit; version.user_id is the true user.
    private_class_method def self.split_by_user_id_from(version)
      whodunnit = version.whodunnit.to_s
      return whodunnit.to_i if whodunnit.match?(/\A\d+\z/)

      impersonation = whodunnit.match(version.whodunnit_impersonator_pattern)
      return impersonation[2].to_i if impersonation

      version.user_id
    end
  end
end
