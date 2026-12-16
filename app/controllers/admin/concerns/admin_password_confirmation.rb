###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

module Admin
  module Concerns
    # Re-confirms the signed-in administrator's own password before an action that grants administrative access
    module AdminPasswordConfirmation
      extend ActiveSupport::Concern

      # While impersonating, the real administrator confirms, not the impersonated user.
      private def admin_password_confirmed?(password)
        return true unless true_user.confirm_password_for_admin_actions?
        return true if true_user.valid_password?(password.to_s)

        if password.present?
          Rails.logger.warn("Admin password confirmation failed: user_id=#{true_user.id} controller=#{controller_name} record_id=#{params[:id]}")
        end
        false
      end
    end
  end
end
