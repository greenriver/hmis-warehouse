###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

module Oauth
  # Decides which user a Doorkeeper token belongs to when the signed-in user may be impersonating
  # another. Returns the impersonated user only when the true user holds the same permissions the
  # Become action requires and the target's effective Superset roles are a subset of theirs.
  class ResourceOwnerResolver
    def self.call(true_user:, impersonated_user_id:)
      new(true_user: true_user, impersonated_user_id: impersonated_user_id).call
    end

    def initialize(true_user:, impersonated_user_id:)
      @true_user = true_user
      @impersonated_user_id = impersonated_user_id
    end

    def call
      return @true_user if @impersonated_user_id.blank?

      target = User.find_by(id: @impersonated_user_id)
      return @true_user unless target && allowed?(target)

      target
    end

    private

    def allowed?(target)
      @true_user.can_edit_users? &&
        @true_user.can_impersonate_users? &&
        target.impersonateable_by?(@true_user) &&
        roles_covered?(target)
    end

    def roles_covered?(target)
      target_roles = Superset.effective_roles_for(target, as_target: true)
      (target_roles - Superset.effective_roles_for(@true_user)).empty?
    end
  end
end
