###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

# https://github.com/greenriver/hmis-warehouse/pull/2933/files#r1164091887
# A local entity's identity in an external system (such as an MCI ID)
# NOTE: The ID values are not necessarily unique. For example two clients
# can share the same MCI ID
module HmisExternalApis
  class ExternalId < GrdaWarehouseBase
    has_paper_trail

    MCI_NAMESPACES = [
      HmisExternalApis::AcHmis::Mci::SYSTEM_ID,
      HmisExternalApis::AcHmis::WarehouseChangesJob::NAMESPACE,
    ].freeze
    # Namespaces written by an external API, so each row records which credential supplied it
    CREDENTIAL_REQUIRED_NAMESPACES = [*MCI_NAMESPACES, HmisExternalApis::AcHmis::Mper::SYSTEM_ID].freeze

    belongs_to :external_request_log, optional: true
    belongs_to :remote_credential, class_name: 'GrdaWarehouse::RemoteCredential', optional: true
    belongs_to :source, polymorphic: true
    belongs_to :client, -> { where(ExternalId.arel_table[:source_type].eq('Hmis::Hud::Client')) }, foreign_key: 'source_id', class_name: 'Hmis::Hud::Client', optional: true

    scope :for_clients, -> { where(ExternalId.arel_table[:source_type].eq('Hmis::Hud::Client')) }
    scope :mci_ids, -> { where(namespace: HmisExternalApis::AcHmis::Mci::SYSTEM_ID) }
    scope :mci_unique_ids, -> { where(namespace: HmisExternalApis::AcHmis::WarehouseChangesJob::NAMESPACE) }

    # Includes rows with a null namespace, which `where.not` would skip
    scope :non_mci, -> { where(arel_table[:namespace].eq(nil).or(arel_table[:namespace].not_in(MCI_NAMESPACES))) }

    validates :value, presence: true
    validates :remote_credential, presence: true, if: -> { CREDENTIAL_REQUIRED_NAMESPACES.include?(namespace) }
  end
end
