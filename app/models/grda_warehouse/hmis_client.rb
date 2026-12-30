###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

class GrdaWarehouse::HmisClient < GrdaWarehouseBase
  include NotifierConfig

  include HasPiiAttributes
  pii_attr :assigned_staff_name, as: :full_name
  pii_attr :case_manager_name, as: :full_name
  pii_attr :counselor_name, as: :full_name
  pii_attr :outreach_counselor_name, as: :full_name
  # Callers JSON.parse this column, so it needs a placeholder rather than nil.
  pii_attr :response, as: :json_text, level: 1, required: true
  pii_attr :processed_fields, as: :json, level: 1
  pii_attr :case_manager_attributes, as: :json, level: 1
  pii_attr :assigned_staff_attributes, as: :json, level: 1
  pii_attr :counselor_attributes, as: :json, level: 1

  belongs_to :client, class_name: 'GrdaWarehouse::Hud::Client', optional: true
  has_one :destination_client, through: :client
  serialize :case_manager_attributes, type: Hash
  serialize :assigned_staff_attributes, type: Hash
  serialize :counselor_attributes, type: Hash
  serialize :outreach_counselor_attributes, type: Hash
  attr_accessor :phone, :email, :language_1, :language_2, :youth_current_zip

  scope :consent_active, -> do
    where(
      arel_table[:consent_confirmed_on].lteq(Date.current).
      and(arel_table[:consent_expires_on].gteq(Date.current)),
    )
  end

  scope :consent_inactive, -> do
    where.not(id: consent_active.select(:id))
  end

  def address_lat_lon
    return unless last_permanent_zip.present?

    lat, lon = ::GrdaWarehouse::Place.lookup_lat_lon(postalcode: last_permanent_zip)
    return { zip: last_permanent_zip, lat: lat, lon: lon } if lat.present?
  rescue ::GrdaWarehouse::Place::GeocodingUnavailable
    nil # show the client without this pin
  end

  def last_permanent_zip
    processed_fields.try(:[], 'hud_last_permanent_zip')
  end

  def processed_youth_current_zip
    processed_fields.try(:[], 'youth_current_zip')
  end

  def primary_language
    processed_fields.try(:[], 'language_1') || processed_fields.try(:[], 'language_2')
  end

  def self.maintain_client_consent
    return unless GrdaWarehouse::Config.get(:release_duration) == 'Use Expiration Date'

    GrdaWarehouse::Hud::Client.revoke_expired_consent
    # all active consent gets a full release
    changed_ids = consent_active.preload(:destination_client).find_each.filter_map do |hmis_client|
      hmis_client.destination_client.id if hmis_client.maintain_client_consent
    end
    GrdaWarehouse::Tasks::GenerateClientRoiAuthorizationsTask.new._perform(client_ids: changed_ids) if changed_ids.any?
  end

  def maintain_client_consent
    d_client = destination_client
    return unless d_client

    expiration_present = consent_expires_on.present? && d_client.consent_expires_on.present?
    expiration_newer = expiration_present && consent_expires_on > d_client.consent_expires_on
    signature_present = consent_confirmed_on.present? && d_client.consent_form_signed_on.present?
    signature_newer = signature_present && consent_confirmed_on > d_client.consent_form_signed_on
    missing_a_date = d_client.consent_form_signed_on.blank? || d_client.consent_expires_on.blank?

    # Fill in missing dates, or update newer dates
    return unless missing_a_date || expiration_newer || signature_newer

    d_client.consent_form_signed_on = consent_confirmed_on if signature_newer || d_client.consent_form_signed_on.blank?
    d_client.consent_expires_on = consent_expires_on if expiration_newer || d_client.consent_expires_on.blank?
    d_client.housing_release_status = d_client.class.full_release_string
    d_client.save if d_client.changed?
  end

  def self.maintain_sexual_orientation(connection_key:, cdid:, site_id:)
    api = EtoApi::Detail.new(trace: false, api_connection: connection_key)
    options = api.demographic_defined_values(cdid: cdid, site_id: site_id).map do |m|
      [m['ID'], m['Text']]
    end.to_h

    where(sexual_orientation: nil).find_each do |hmis_client|
      value = JSON.parse(hmis_client.response).try(:[], 'CustomDemoData')&.select { |m| m['CDID'] == cdid }&.first&.try(:[], 'value')
      hmis_client.update(sexual_orientation: options[value.to_i])
    end
  end
end
