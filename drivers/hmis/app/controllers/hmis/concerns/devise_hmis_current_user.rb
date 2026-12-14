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
    # if a write that began before sign-out restores it.
    def rotate_session_token
      user = warden.user(scope: :hmis_user, run_callbacks: false)
      return unless user

      user.rotate_unique_session_id!(from: warden.session(:hmis_user)['unique_session_id'])
    end

    # Like rotate_session_token, but this session takes the new token and stays signed in.
    def renew_session_token
      user = warden.user(scope: :hmis_user, run_callbacks: false)
      return unless user

      scope_session = warden.session(:hmis_user)
      token = user.rotate_unique_session_id!(from: scope_session['unique_session_id'])
      scope_session['unique_session_id'] = token if token
    end

    # Defined only because Hmis::UsersController#show calls it on both arms.
    def terminal_account_error
      nil
    end
  end
end
