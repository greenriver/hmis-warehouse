###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

# For saved reports whose client rows (+data+, each with an 'id') can be narrowed by a name filter.
# The name filter matches a restricted client only when the runner can view it under
# can_view_restricted_clients, so another viewer must not learn that such a client matched.
module GrdaWarehouse::WarehouseReports::NameFilteredClients
  extend ActiveSupport::Concern

  class_methods do
    # Ids of the +reports+ whose client count would show +user+ that a client they can't view
    # matched the name filter.
    # @param reports [Enumerable<GrdaWarehouse::WarehouseReports::Base>] loaded with or without +data+
    # @param user [User]
    # @return [Set<Integer>]
    def ids_with_client_count_hidden_from(reports, user)
      name_filtered_ids = reports.select(&:name_filtered?).map(&:id)
      return Set.new if name_filtered_ids.empty?

      client_ids_by_report = where(id: name_filtered_ids).
        pluck(:id, Arel.sql("jsonb_path_query_array(data::jsonb, '$[*].id')")).
        to_h { |id, client_ids| [id, Array(client_ids)] }
      context = user.policy_context
      context.preload_client_restrictions(client_ids_by_report.values.flatten)
      client_ids_by_report.select { |_, client_ids| client_ids.any? { |client_id| context.client_restricted?(client_id) } }.keys.to_set
    end
  end

  def name_filtered?
    parameters&.dig('filter', 'name').present?
  end

  # The client rows +user+ may see. A name-filtered report drops clients restricted for +user+,
  # matching what the same search would return if +user+ ran it.
  # @param user [User]
  # @return [Array<Hash>]
  def clients_visible_to(user)
    rows = Array(data)
    return rows unless name_filtered?

    context = user.policy_context
    context.preload_client_restrictions(rows.map { |row| row['id'] })
    rows.reject { |row| context.client_restricted?(row['id']) }
  end
end
