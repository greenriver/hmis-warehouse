###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

# Decides which help entries an app lists when browsing, searching, looking up topics and suggesting
# help. Kb::Library applies it, so callers don't check `portals` or `available?` themselves.
#
# These are relevance rules, not access control. Opening an entry by its link ignores them.
# @see docs/features/warehouse/kb.md
class Kb::Visibility
  # The portals whose entries each app lists. To show HMIS-only entries in the warehouse, add the HMIS
  # portal to the warehouse's list.
  LISTED_PORTALS = {
    Kb::Entry::WAREHOUSE_PORTAL => [Kb::Entry::WAREHOUSE_PORTAL],
    Kb::Entry::HMIS_PORTAL => [Kb::Entry::HMIS_PORTAL],
  }.freeze

  # `portal` is the app the reader is in. Raises KeyError for an unknown one.
  def initialize(portal:)
    @listed_portals = LISTED_PORTALS.fetch(portal)
  end

  def listed?(entry)
    for_app?(entry) && entry.available?
  end

  # Ignores whether the entry's required features are on
  def for_app?(entry)
    entry.portals.intersect?(@listed_portals)
  end
end
