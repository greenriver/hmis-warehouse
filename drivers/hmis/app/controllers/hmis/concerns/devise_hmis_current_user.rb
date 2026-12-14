###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

# Devise/Warden-path behavior for HMIS controllers; Hmis::Concerns::JwtHmisCurrentUser is the JWT
# arm's equivalent. Devise-only HMIS behavior belongs here, so the teardown is a single-file delete.
module Hmis::Concerns::DeviseHmisCurrentUser
  extend ActiveSupport::Concern

  included do
    private

    def session_duration_seconds
      Devise.timeout_in.in_seconds
    end

    # Devise's timeout restarts on every request, so there is no fixed expiry to report.
    def session_remaining_seconds
      nil
    end

    # A session still holding the old token is signed out by session_limitable on its next request, even
    # if a write that began before sign-out restores it. Only the current session rotates, so signing out a
    # session that a newer sign-in displaced leaves the newer one intact. The conditional update makes the
    # check and the rotation one statement. Hmis::User and User share the users table, so the column is
    # named rather than going through alias_attribute.
    def rotate_session_token
      user = warden.user(scope: :hmis_user, run_callbacks: false)
      return unless user

      Hmis::User.where(id: user.id, hmis_unique_session_id: warden.session(:hmis_user)['unique_session_id']).
        update_all(hmis_unique_session_id: Devise.friendly_token)
    end

    # Defined only because Hmis::UsersController#show calls it on both arms.
    def terminal_account_error
      nil
    end
  end
end
