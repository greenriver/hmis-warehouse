###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

# A client ID type that an HMIS data source shows and searches. The values are ExternalId rows in the
# type's namespace.
#
# url_template is optional: an https URL with {value} in the path or query.
#
# Load external ID values in all upper or all lower case. Search finds a mixed-case value only when it is typed exactly.
module HmisExternalApis
  class ExternalIdType < GrdaWarehouseBase
    PLACEHOLDER = '{value}'

    has_paper_trail
    attr_readonly :namespace, :data_source_id

    belongs_to :data_source, class_name: 'GrdaWarehouse::DataSource'
    has_many :external_ids, class_name: 'HmisExternalApis::ExternalId', primary_key: :namespace, foreign_key: :namespace, dependent: :restrict_with_error

    normalizes :label, with: ->(label) { label.squish }

    validates :namespace, presence: true, uniqueness: true
    validates :namespace, exclusion: { in: HmisExternalApis::ExternalId::CREDENTIAL_REQUIRED_NAMESPACES, message: 'is reserved' }
    validates :label, presence: true, uniqueness: { scope: :data_source_id, case_sensitive: false }
    validate :namespace_has_no_surrounding_spaces
    validate :url_template_is_valid, unless: -> { url_template.nil? }
    validate :data_source_is_hmis, on: :create

    # Nil for a template that fails validation, since writes can skip validation.
    #
    # @param value [String] external ID value
    # @return [String, nil]
    def url_for(value)
      @url_template_checks ||= Hash.new { |checks, template| checks[template] = valid_url_template?(template) }
      return unless @url_template_checks[url_template]

      url_template.gsub(PLACEHOLDER, ERB::Util.url_encode(value))
    end

    private

    def namespace_has_no_surrounding_spaces
      errors.add(:namespace, 'must not start or end with a space') if namespace && namespace != namespace.strip
    end

    def url_template_is_valid
      errors.add(:url_template, "must be an https URL with #{PLACEHOLDER} only in the path or query") unless valid_url_template?(url_template)
    end

    def data_source_is_hmis
      errors.add(:data_source, 'must be an HMIS data source') if data_source && !data_source.hmis?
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
  end
end
