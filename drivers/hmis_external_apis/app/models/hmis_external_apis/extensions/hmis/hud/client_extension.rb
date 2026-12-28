###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

module HmisExternalApis
  module Hmis
    module Hud
      module ClientExtension
        extend ActiveSupport::Concern
        include HmisExternalApis::ExternallyIdentifiedMixin

        included do
          has_many :external_ids, class_name: 'HmisExternalApis::ExternalId', as: :source, dependent: :destroy
          # ID types of the client's data source
          has_many :external_id_types, -> { order(:position, :id) }, class_name: 'HmisExternalApis::ExternalIdType', primary_key: :data_source_id, foreign_key: :data_source_id
          has_many :external_referral_household_members, class_name: 'HmisExternalApis::AcHmis::ReferralHouseholdMember', dependent: :destroy, inverse_of: :client
          has_many :ac_hmis_mci_ids,
                   -> { where(namespace: HmisExternalApis::AcHmis::Mci::SYSTEM_ID) },
                   class_name: 'HmisExternalApis::ExternalId',
                   as: :source
          has_one :ac_hmis_mci_unique_id,
                  -> { where(namespace: HmisExternalApis::AcHmis::WarehouseChangesJob::NAMESPACE) },
                  class_name: 'HmisExternalApis::ExternalId',
                  as: :source

          # prepend is needed to destroy referrals before household_members are destroyed
          before_destroy :destroy_hoh_external_referrals, prepend: true

          # Validate First/Last is required, regardless of project
          validate :validate_first_last, on: [:client_form, :new_client_enrollment_form]
          # Validate DOB/DQ fields (required if clearance is required)
          # This is called from enrollment_extension validator, when the Client & Enrollment are being created at the same time
          validate :validate_required_fields_for_clearance, on: :enrollment_requiring_mci

          # On Client form submission, validate that client has MCI ID (if required)
          validate :validate_mci_id_exists, on: :client_form

          # remove referrals where this client is the the HOH
          def destroy_hoh_external_referrals
            HmisExternalApis::AcHmis::Referral.
              where(id: external_referral_household_members.heads_of_households.select(:referral_id)).
              each(&:destroy!)
          end

          # Used by ClientSearch concern
          def self.search_by_external_id(where, text)
            client_ids = client_ids_for_external_id(text)
            return where unless client_ids.any?

            where.or(arel_table[:id].in(client_ids))
          end

          # IDs of clients in the current relation that hold text as an external ID.
          # Lookups use hash conditions so the value stays a bound parameter, out of logged SQL.
          #
          # @param text [String] search term
          # @param include_mci [Boolean] also match the MCI namespaces, for alphanumeric terms when MCI is enabled
          # @return [Array<Integer>]
          def self.client_ids_for_external_id(text, include_mci: true)
            ids = client_ids_for_configured_external_id(text)
            ids |= client_ids_for_mci_external_id(text) if include_mci
            ids
          end

          # A configured namespace matches only clients in its type's data source.
          # A failed type lookup raises: leaving out ID matches would make an existing client look
          # absent, and staff could create a duplicate.
          #
          # The case variants keep the lookup on the plain indexes on external_ids.value; comparing LOWER(value) would
          # need its own index. uidx_external_id_ns_value is case-sensitive, so two clients can hold values that differ
          # only by case.
          private_class_method def self.client_ids_for_configured_external_id(text)
            data_source_ids = HmisExternalApis::ExternalIdType.pluck(:namespace, :data_source_id).to_h
            return [] if data_source_ids.empty?

            matches = HmisExternalApis::ExternalId.
              where(source_type: sti_name, namespace: data_source_ids.keys, value: [text, text.upcase, text.downcase].uniq).
              pluck(:namespace, :source_id)
            return [] if matches.empty?

            allowed = matches.to_set { |namespace, client_id| [client_id, data_source_ids.fetch(namespace)] }
            all.where(id: matches.map(&:last)).pluck(:id, :data_source_id).
              filter_map { |pair| pair.first if allowed.include?(pair) }.
              uniq
          end

          private_class_method def self.client_ids_for_mci_external_id(text)
            return [] unless text.match?(/\A[[[:alnum:]]-]+\z/) && HmisExternalApis::AcHmis::Mci.enabled?

            client_ids = HmisExternalApis::ExternalId.
              where(source_type: sti_name, namespace: HmisExternalApis::ExternalId::MCI_NAMESPACES, value: text).
              pluck(:source_id)
            return [] if client_ids.empty?

            all.where(id: client_ids).pluck(:id).uniq
          end

          def mci_cleared?
            return true if create_mci_id
            return true if ac_hmis_mci_ids.exists?

            # Check external_ids in addition to ac_hmis_mci_ids because if the id is unpersisted,
            # it will only be accessible this way
            external_ids.detect { |id| id.namespace == HmisExternalApis::AcHmis::Mci::SYSTEM_ID }.present?
          end

          # MCI after_save hook for attributes that get set by the ClientProcessor.
          attr_accessor :create_mci_id
          attr_accessor :update_mci_attributes
          after_save do
            next unless HmisExternalApis::AcHmis::Mci.enabled?

            if create_mci_id
              self.create_mci_id = nil
              HmisExternalApis::AcHmis::Mci.new.create_mci_id(self)
            end

            # For MCI-linked clients, we notify the MCI any time relevant fields change (name, dob, etc).
            if update_mci_attributes
              self.update_mci_attributes = nil
              trigger_columns = HmisExternalApis::AcHmis::UpdateMciClientJob::MCI_CLIENT_COLS
              relevant_fields_changed = trigger_columns.any? { |field| previous_changes&.[](field) }
              HmisExternalApis::AcHmis::UpdateMciClientJob.perform_later(client_id: id) if relevant_fields_changed
            end
          end

          private def requires_mci_clearance?
            return false unless HmisExternalApis::AcHmis::Mci.enabled?
            # If brand new Client record (NOT in context of an Enrollment), then MCI clearance is required
            return true if new_record?

            # MCI clearance is required unless this client is ONLY enrolled at SO/NBN program(s)
            ptypes = HmisExternalApis::AcHmis::Mci::PROJECT_TYPES_NOT_REQUIRING_CLEARANCE
            so_nbn_enrollment_count = enrollments.with_project_type(ptypes).size
            only_so_nbn_enrollments = so_nbn_enrollment_count.positive? && so_nbn_enrollment_count == enrollments.size

            !only_so_nbn_enrollments
          end

          private def validate_required_fields_for_clearance
            return unless HmisExternalApis::AcHmis::Mci.enabled?

            errors.add :name_data_quality, :invalid, message: 'must be Full Name' unless name_data_quality == 1
            errors.add :dob, :required unless dob.present?
            errors.add :dob_data_quality, :invalid, message: 'must be Full DOB' unless dob_data_quality == 1
          end

          private def validate_first_last
            return unless HmisExternalApis::AcHmis::Mci.enabled?

            # First and Last are required, regardless of context
            errors.add :first_name, :required unless first_name.present?
            errors.add :last_name, :required unless last_name.present?

            # If this client has already cleared MCI, then the DOB/DQ fields must be present, regardless of whether clearance was required in the first place.
            validate_required_fields_for_clearance if mci_cleared?
          end

          private def validate_mci_id_exists
            return unless HmisExternalApis::AcHmis::Mci.enabled?
            return unless requires_mci_clearance?

            # Valid if client has an MCI ID, or is going to create one
            return if mci_cleared?

            # Validate that DOB/DQ fields are there. This is needed so you can't go back and remove fields from a cleared client.
            validate_required_fields_for_clearance

            # Add in some custom options (handled by HmisErrors::Error) so it shows up on the correct fields
            full_msg = HmisExternalApis::AcHmis::Mci::MCI_REQUIRED_MSG
            errors.add :id, :required, attribute_override: :mci_id, readable_attribute: 'MCI ID', full_message: full_msg
          end
        end
      end
    end
  end
end
