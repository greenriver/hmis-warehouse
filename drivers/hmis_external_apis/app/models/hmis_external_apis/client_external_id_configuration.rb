###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

# Client ID types that an HMIS data source shows and searches, read from AppConfigProperty.
#
# The value is a list of objects:
# - data_source_id (Integer) HMIS data source the type belongs to
# - namespace (String) ExternalId namespace, unique across the list
# - label (String) display name, unique within the data source ignoring case and extra spaces
# - url_template (String, optional) https URL with {value} in the path or query
#
# Load external ID values in all upper or all lower case. Search finds a mixed-case value only when it is typed exactly.
#
# Error messages name the entry and field, never the configured value.
module HmisExternalApis
  class ClientExternalIdConfiguration
    class Misconfiguration < StandardError; end

    KEY = 'hmis/client_external_id_types'
    PLACEHOLDER = '{value}'
    FIELDS = ['data_source_id', 'namespace', 'label', 'url_template'].freeze

    IdType = Data.define(:data_source_id, :namespace, :label, :url_template) do
      def url_for(value)
        url_template&.gsub(PLACEHOLDER, ERB::Util.url_encode(value))
      end
    end

    # @param value [Object, nil] value to check in place of the stored one
    def initialize(value: nil)
      @value = value
    end

    def types
      @types ||= load_types
    end

    def types_for(data_source_id)
      types.select { |type| type.data_source_id == data_source_id }
    end

    def namespaces
      types.map(&:namespace)
    end

    private

    def load_types
      entries = @value.nil? ? AppConfigProperty.find_by(key: KEY)&.value : @value
      return [] if entries.nil?

      invalid!('must be a list') unless entries.is_a?(Array)

      # Includes deleted data sources, so deleting one does not invalidate the types of the others
      hmis_data_source_ids = ::GrdaWarehouse::DataSource.with_deleted.hmis.pluck(:id)
      seen_namespaces = Set.new
      seen_labels = Set.new
      entries.map.with_index do |entry, index|
        type = build_type(entry, index, hmis_data_source_ids)
        invalid!("entry #{index} has a duplicate namespace") unless seen_namespaces.add?(type.namespace)
        invalid!("entry #{index} has a duplicate label in its data source") unless seen_labels.add?([type.data_source_id, type.label.squish.downcase])

        type
      end
    end

    def build_type(entry, index, hmis_data_source_ids)
      invalid!("entry #{index} must be an object") unless entry.is_a?(Hash)
      invalid!("entry #{index} has an unknown field; allowed fields are #{FIELDS.join(', ')}") if (entry.keys - FIELDS).any?

      data_source_id, namespace, label, url_template = entry.values_at(*FIELDS)
      invalid!("entry #{index} data_source_id must be the integer ID of an HMIS data source") unless data_source_id.is_a?(Integer) && hmis_data_source_ids.include?(data_source_id)
      invalid!("entry #{index} namespace must be a non-blank string") unless namespace.is_a?(String) && namespace.present?
      invalid!("entry #{index} uses a reserved namespace") if HmisExternalApis::ExternalId::CREDENTIAL_REQUIRED_NAMESPACES.include?(namespace)
      invalid!("entry #{index} label must be a non-blank string") unless label.is_a?(String) && label.present?
      invalid!("entry #{index} url_template must be an https URL with #{PLACEHOLDER} only in the path or query") unless url_template.nil? || valid_url_template?(url_template)

      IdType.new(data_source_id: data_source_id, namespace: namespace, label: label, url_template: url_template)
    end

    def valid_url_template?(template)
      return false unless template.is_a?(String) && !template.match?(/\s/)

      # URI rejects braces, so parse with a stand-in token
      token = 'external-id-value'
      return false if template.include?(token)

      uri = URI.parse(template.gsub(PLACEHOLDER, token))
      return false unless uri.is_a?(URI::HTTPS) && uri.host.present? && uri.userinfo.nil?

      placeholders = template.scan(PLACEHOLDER).size
      placeholders.positive? && "#{uri.path}?#{uri.query}".scan(token).size == placeholders
    rescue URI::InvalidURIError
      false
    end

    def invalid!(problem)
      raise Misconfiguration, "#{KEY}: #{problem}"
    end
  end
end
