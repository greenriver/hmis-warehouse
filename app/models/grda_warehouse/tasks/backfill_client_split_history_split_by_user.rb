###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

# One-time backfill, run by the :backfill_client_split_history_split_by_user TaskQueue task.
# Fills in ClientSplitHistory#split_by_user_id for splits recorded before the column existed,
# using the paper_trail create version of the split-off client (Client#split creates that
# client, so its create version records who ran the split). Rows with no usable version stay nil.
# Idempotent: only touches rows where split_by_user_id is nil.
# Remove with the TaskQueue registration once rolled out.
module GrdaWarehouse::Tasks
  class BackfillClientSplitHistorySplitByUser
    def run!
      GrdaWarehouse::ClientSplitHistory.where(split_by_user_id: nil).find_each do |split|
        version = split_into_create_version(split)
        next unless version

        user_id = split_by_user_id_from(version)
        next unless user_id

        split.update_columns(split_by_user_id: user_id)
      end
    end

    private def split_into_create_version(split)
      GrdaWarehouse::Version.
        where(
          item_type: GrdaWarehouse::Hud::Client.polymorphic_name,
          item_id: split.split_into,
          event: 'create',
        ).
        order(:id).
        first
    end

    # Prefer the current user recorded in whodunnit; version.user_id is the true user.  These differ during impersonation.
    private def split_by_user_id_from(version)
      whodunnit = version.whodunnit.to_s
      return whodunnit.to_i if whodunnit.match?(/\A\d+\z/)

      impersonation = whodunnit.match(version.whodunnit_impersonator_pattern)
      return impersonation[2].to_i if impersonation

      version.user_id
    end
  end
end
