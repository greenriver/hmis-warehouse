###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

module Hmis
  module Users
    class OmniauthCallbacksController < Devise::OmniauthCallbacksController
      include OmniauthCallbackBehavior

      protected

      def handle_success(user)
        # A session that left the signed-in state without a sign-out can still hold the previous impersonation.
        session.delete(:impersonated_hmis_user_id)
        sign_in(:hmis_user, user, event: :authentication)
        log('sign-in success')
        set_csrf_cookie
        redirect_to hmis_host_url, allow_other_host: true
      end

      def set_csrf_cookie
        cookies['CSRF-Token'] = form_authenticity_token
      end

      def user_scope
        Hmis::User
      end

      def hmis_host_url
        host = ENV.fetch('HMIS_HOSTNAME')
        "https://#{host}"
      end

      def handle_2fa(user)
        log '2fa'
        raise "2fa not supported for Hmis::User##{user.id}"
      end
    end
  end
end
