###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

class Hmis::Hud::ClientExternalIdentifierCollection
  attr_accessor :client, :ac_hmis_mci_ids, :warehouse_client_source, :external_ids, :external_id_types

  def initialize(client:, ac_hmis_mci_ids:, warehouse_client_source: nil, external_ids: [], external_id_types: [])
    self.client = client
    self.ac_hmis_mci_ids = ac_hmis_mci_ids
    self.warehouse_client_source = warehouse_client_source
    self.external_ids = external_ids
    self.external_id_types = external_id_types
  end

  def hmis_identifiers
    [
      {
        type: :client_id,
        identifier: client.id,
        label: 'HMIS ID',
      },
      {
        type: :personal_id,
        identifier: client.personal_id,
        label: 'Personal ID',
      },
      {
        type: :warehouse_id,
        identifier: warehouse_client_source&.destination_id,
        url: warehouse_url,
        label: 'Warehouse ID',
      },
    ]
  end

  def mci_identifiers
    return [] unless HmisExternalApis::AcHmis::Mci.enabled?

    if ac_hmis_mci_ids.present?
      ac_hmis_mci_ids.map do |mci_id|
        {
          type: :mci_id,
          identifier: mci_id.value,
          url: clientview_url(mci_id.value),
          label: 'MCI ID',
        }
      end
    else
      [
        {
          type: :mci_id,
          identifier: nil,
          url: nil,
          label: 'MCI ID',
        },
      ]
    end
  end

  # Entries for the configured ID types, in configured order
  def configured_identifiers
    ids_by_namespace = external_ids.sort_by(&:id).group_by(&:namespace)
    external_id_types.flat_map do |type|
      ids_by_namespace.fetch(type.namespace, []).map do |external_id|
        {
          type: :external_id,
          namespace: type.namespace,
          identifier: external_id.value,
          url: type.url_for(external_id.value),
          label: type.label,
        }
      end
    end
  end

  protected

  def warehouse_url
    "https://#{ENV['FQDN']}/clients/#{client.id}/from_source"
  end

  def clientview_url(mci_id_value)
    link_base = HmisExternalApis::AcHmis::Clientview.link_base
    return unless link_base&.present? && mci_id_value&.present?

    "#{link_base}/ClientInformation/Profile/#{mci_id_value}?aid=2"
  end
end
