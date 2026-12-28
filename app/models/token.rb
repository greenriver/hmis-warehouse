###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

# Used to generate a link in a "note added" email. TokensController redirects /tokens/:token to `path`.
# This is not a credential: the recipient must still sign in and have access to the page.
#
# Links stop working one month after creation, or at `expires_at` if that is sooner.
class Token < ApplicationRecord

  # initially make tokens valid for one month
  scope :valid, -> do
    where(created_at: (validity_length.ago..Time.now)).
    where(arel_table[:expires_at].eq(nil).or(arel_table[:expires_at].gt(Time.now)))
  end

  def self.validity_length
    1.months
  end

  def self.tokenize path
    create(
      token: SecureRandom.uuid,
      path: path,
    )
  end
end
