###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

# One help entry, independent of where it is stored. Kb::EntryFile builds them from kb/.
class Kb::Entry
  WAREHOUSE_PORTAL = 'warehouse'
  HMIS_PORTAL = 'hmis'
  # The apps an entry can be for
  PORTALS = [WAREHOUSE_PORTAL, HMIS_PORTAL].freeze

  attr_reader :slug, :title, :summary, :body, :portals, :requires_features, :topics, :search_terms

  # `search_terms` are words for search to match that the entry's text doesn't use. Readers don't see them.
  def initialize(
    slug:,
    title:,
    summary:,
    body:,
    portals: [],
    requires_features: [],
    topics: [],
    search_terms: []
  )
    @slug = slug
    @title = title
    @summary = summary
    @body = body
    @portals = portals
    @requires_features = requires_features
    @topics = topics
    @search_terms = search_terms
  end

  # Folder names from the top of kb/ down, e.g. ['enrollments', 'exits']
  def folders
    slug.split('/')[...-1]
  end

  # Only these entries can link to warehouse pages, because HMIS users may not have a warehouse login.
  def warehouse_only?
    portals.uniq == [WAREHOUSE_PORTAL]
  end

  # Whether this installation has every feature the entry requires. Checked on every call.
  def available?
    requires_features.all? { |feature| Kb::InstallationFeatures.enabled?(feature) }
  end
end
