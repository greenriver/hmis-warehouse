###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

# generic key value store for db-managed config
# @see docs/features/warehouse/app-config-property.md
class AppConfigProperty < ApplicationRecord
  has_paper_trail

  before_validation :strip_whitespace

  validates :key, presence: true, uniqueness: true
  validates :value, presence: true
  validate :value_input_is_valid_json
  validate :client_external_id_types_are_valid, if: -> { key == HmisExternalApis::ClientExternalIdConfiguration::KEY }

  def value_input
    @value_input || (value.is_a?(Enumerable) ? JSON.pretty_generate(value) : value&.to_json)
  end

  def value_input=(val)
    @value_input = val
    if val.blank?
      self.value = nil
      @json_error = nil
    else
      begin
        self.value = JSON.parse(val)
        @json_error = nil
      rescue JSON::ParserError => e
        @json_error = e.message
        self.value = nil
      end
    end
  end

  private

  def value_input_is_valid_json
    return if @value_input.nil?

    if @value_input.blank?
      errors.add(:value_input, :blank)
    elsif @json_error
      errors.add(:value_input, "is not valid JSON: #{@json_error}")
    end
  end

  def client_external_id_types_are_valid
    return if value.blank?

    HmisExternalApis::ClientExternalIdConfiguration.new(value: value).types
  rescue HmisExternalApis::ClientExternalIdConfiguration::Misconfiguration => e
    errors.add(:value_input, e.message)
  end

  def strip_whitespace
    self.key = key&.strip
  end
end
