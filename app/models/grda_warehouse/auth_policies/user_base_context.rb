###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

# @see docs/features/warehouse/warehouse-auth-policies.md

require 'memery'

class GrdaWarehouse::AuthPolicies::UserBaseContext
  include Memery
  attr_reader :user

  EMPTY_SET = Set.new.freeze

  def initialize(user)
    raise ArgumentError, 'must be a user' unless user.is_a?(User)

    @user = user
  end

  memoize def client_roi_loader
    GrdaWarehouse::AuthPolicies::ContextLoaders::ClientRoiLoader.new(@user, miss_tracker: preload_miss_tracker)
  end

  memoize def restricted_client_loader
    GrdaWarehouse::AuthPolicies::ContextLoaders::RestrictedClientLoader.new(miss_tracker: preload_miss_tracker)
  end

  # True when the client's PII is hidden from this user. A restricted client is visible to a user
  # with can_view_restricted_clients at a project where any source in its identity is enrolled.
  # A retention-inactive client is hidden from everyone.
  def client_restricted?(client_id)
    return false unless client_id # keep first: nil must never cost a query
    return false unless restricted_client_loader.restricted?(client_id)
    return true if restricted_client_loader.inactive?(client_id)

    !can_view_restricted_client?(client_id)
  end

  # Whether can_view_restricted_clients covers this client: the user holds it at a project where a
  # source client in the client's warehouse identity is enrolled.
  def can_view_restricted_client?(client_id)
    return false if client_id.nil? || restricted_client_project_ids.empty?

    preload_client(client_id)
    identity_source_ids(client_id).any? do |source_id|
      enrolled_project_ids_for_client(source_id).any? { |project_id| restricted_client_project_ids.include?(project_id) }
    end
  end

  # Projects where the user holds can_view_restricted_clients. viewable_by_entity ignores the
  # permission for legacy users (their roles are global), so the user-level check supplies the
  # role half of the legacy role-and-access-group intersection. viewable_by is not used because it
  # drops confidential projects for some users, and an enrollment there still counts.
  memoize def restricted_client_project_ids
    return EMPTY_SET unless user.can_view_restricted_clients?

    GrdaWarehouse::Hud::Project.viewable_by_entity(user, permission: :can_view_restricted_clients).pluck(:id).to_set.freeze
  end

  # For callers that only need restriction redaction and have no other client-keyed lookups you can use preload_client_restrictions
  # Use preload_client_dependencies if the caller will check other client-keyed lookups.
  def preload_client_restrictions(client_ids)
    restricted_client_loader.preload(client_ids)
    return if restricted_client_project_ids.empty?

    # Only restricted, active clients can be made visible; they need their enrollments loaded.
    overridable = client_ids.compact.uniq.select { |id| restricted_client_loader.restricted?(id) && !restricted_client_loader.inactive?(id) }
    preload_client_dependencies(overridable)
  end

  # Warms every client-keyed lookup a client policy or PII check reads, for a list of clients.
  # Takes source or destination ids and widens them to each whole warehouse identity (the
  # destination and all of its sources): policies check source clients, while restriction and ROI
  # checks are often made by destination id. Ids already preloaded on this context are skipped.
  # @param client_ids [Enumerable<Integer, nil>]
  def preload_client_dependencies(client_ids)
    requested = client_ids.to_a.compact.uniq.reject { |id| preloaded_client_ids.include?(id) }
    return if requested.empty?

    links = GrdaWarehouse::HiddenClients.identity_links(requested)
    ids = (requested + links.flatten).uniq
    record_identity_source_ids(ids, links)
    restricted_client_loader.preload(ids, identity_links: links)
    client_roi_loader.preload(links.map(&:last).uniq)
    preload_client_grants(ids)
    preloaded_client_ids.merge(ids)
  end

  # For policies that resolve one client at a time. Free when a caller already preloaded the
  # client's identity; otherwise preloads it and counts a :destination_clients miss.
  def preload_client(client_id)
    return if client_id.nil? || preloaded_client_ids.include?(client_id)

    preload_miss_tracker.call(:destination_clients, client_id)
    preload_client_dependencies([client_id])
  end

  memoize private def preloaded_client_ids
    Set.new
  end

  # Source client ids in each client's warehouse identity, filled by preload_client_dependencies.
  memoize private def identity_source_ids_by_client
    {}
  end

  private def identity_source_ids(client_id)
    identity_source_ids_by_client.fetch(client_id) { [client_id] }
  end

  # @param links [Array<Array(Integer, Integer)>] [source_id, destination_id] pairs covering +ids+
  private def record_identity_source_ids(ids, links)
    sources_by_destination = links.group_by(&:last).transform_values { |pairs| pairs.map(&:first) }
    destination_by_source = links.to_h
    ids.each do |id|
      destination_id = sources_by_destination.key?(id) ? id : destination_by_source[id]
      identity_source_ids_by_client[id] = destination_id ? sources_by_destination[destination_id] : [id]
    end
  end

  memoize private def preload_miss_tracker
    GrdaWarehouse::AuthPolicies::PreloadMissTracker.new
  end
end
