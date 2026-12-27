###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

module HmisExternalApis
  module AppConfigPropertyExtension
    extend ActiveSupport::Concern

    included do
      validate :client_external_id_types_are_valid, if: -> { key == HmisExternalApis::ClientExternalIdConfiguration::KEY }
    end

    private

    def client_external_id_types_are_valid
      return if value.blank?

      HmisExternalApis::ClientExternalIdConfiguration.new(value: value).types
    rescue HmisExternalApis::ClientExternalIdConfiguration::Misconfiguration => e
      errors.add(:value_input, e.message)
    end
  end
end
