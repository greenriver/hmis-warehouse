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

      included do
        rescue_from 'WithAdvisoryLock::FailedToAcquireLock', with: :render_admin_role_grant_lock_timeout
      end

      # Declare before the callback that loads the record, so the record is read after the lock is held
      private def with_admin_role_grant_lock(&)
        ApplicationRecord.with_advisory_lock!(
          ADMIN_ROLE_GRANT_LOCK_NAME,
          timeout_seconds: ADMIN_ROLE_GRANT_LOCK_TIMEOUT_SECONDS,
          disable_query_cache: true,
          &
        )
      end

      # Renders instead of redirecting back, because the previous page can be a confirm page that only answers POST
      private def render_admin_role_grant_lock_timeout
        Rails.logger.warn("Admin role grant lock timed out: controller=#{controller_name} action=#{action_name}")
        render(template: 'errors/save_in_progress', formats: [:html], status: :conflict)
      end
    end
  end
end
