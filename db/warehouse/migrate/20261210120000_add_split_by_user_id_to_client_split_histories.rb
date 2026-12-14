###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

class AddSplitByUserIdToClientSplitHistories < ActiveRecord::Migration[8.1]
  def change
    # References users.id in the primary (app) database, so no foreign key.
    # Records current_user (the impersonated user, when impersonating) who ran the split.
    add_column :client_split_histories, :split_by_user_id, :bigint
  end
end
