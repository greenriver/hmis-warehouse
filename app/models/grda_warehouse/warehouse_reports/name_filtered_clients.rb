###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

# For saved reports whose client rows (+data+, each with an 'id') can be narrowed by a name filter.
# The name filter matches a restricted client only when the runner can view it under
# can_view_restricted_clients, so on a name-filtered report each viewer sees only the clients they
# may view, in the rows and in the count.
module GrdaWarehouse::WarehouseReports::NameFilteredClients
  extend ActiveSupport::Concern

  class_methods do
    # Client counts for +user+ on the name-filtered +reports+, keyed by report id. Other reports
    # are absent; use their +client_count+.
    # @param reports [Enumerable<GrdaWarehouse::WarehouseReports::Base>] loaded with or without +data+
    # @param user [User]
    # @return [Hash{Integer => Integer}]
    def visible_client_counts(reports, user)
      name_filtered_ids = reports.select(&:name_filtered?).map(&:id)
      return {} if name_filtered_ids.empty?

      client_ids_by_report = where(id: name_filtered_ids).
        pluck(:id, Arel.sql("jsonb_path_query_array(data::jsonb, '$[*].id')")).
        to_h { |id, client_ids| [id, Array(client_ids)] }
      context = user.policy_context
      context.preload_client_restrictions(client_ids_by_report.values.flatten)
      client_ids_by_report.transform_values { |client_ids| client_ids.count { |client_id| !context.client_restricted?(client_id) } }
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
