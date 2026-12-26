###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

module Admin
  module Concerns
    # Runs the administrative role check and the save it allows one request at a time, across every page that includes this
    module AdminRoleGrantLock
      extend ActiveSupport::Concern

      ADMIN_ROLE_GRANT_LOCK_NAME = 'AdminRoleGrant'
      ADMIN_ROLE_GRANT_LOCK_TIMEOUT_SECONDS = 5

      # Declare before the callback that loads the record, so the record is read after the lock is held
      private def with_admin_role_grant_lock(&)
        ApplicationRecord.with_advisory_lock!(
          ADMIN_ROLE_GRANT_LOCK_NAME,
          timeout_seconds: ADMIN_ROLE_GRANT_LOCK_TIMEOUT_SECONDS,
          disable_query_cache: true,
          &
        )
      end
    end
  end
end
