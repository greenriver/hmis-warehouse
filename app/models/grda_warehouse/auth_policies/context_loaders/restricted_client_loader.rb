###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

module GrdaWarehouse::AuthPolicies::ContextLoaders
  # Answers whether a client is hidden (HMIS-restricted or retention-inactive, see
  # GrdaWarehouse::HiddenClients). Both populations can be large, so neither is loaded whole:
  # #preload resolves a page of ids in a fixed number of queries and memoizes each answer.
  class RestrictedClientLoader
    # @param miss_tracker [GrdaWarehouse::AuthPolicies::PreloadMissTracker, nil]
    def initialize(miss_tracker: nil)
      @miss_tracker = miss_tracker
      @hidden = {}
      @inactive = {}
    end

    # True when the client is hidden for any reason: restricted or retention-inactive.
    def restricted?(client_id)
      lookup(@hidden, client_id)
    end

    # True when the client is hidden because its identity is retention-inactive.
    def inactive?(client_id)
      lookup(@inactive, client_id)
    end

    # @param identity_links [Array<Array(Integer, Integer)>, nil] identity links covering +client_ids+, when the caller has them
    def preload(client_ids, identity_links: nil)
      missing = client_ids.compact.uniq.reject { |id| @hidden.key?(id) }
      return if missing.empty?

      inactive = GrdaWarehouse::HiddenClients.inactive_subset(missing)
      found = GrdaWarehouse::HiddenClients.restricted_subset(missing, identity_links: identity_links) | inactive
      missing.each do |id|
        @hidden[id] = found.include?(id)
        @inactive[id] = inactive.include?(id)
      end
    end

    private def lookup(answers, client_id)
      return false unless client_id # keep first: callers rely on nil costing no query
      return answers[client_id] if answers.key?(client_id)

      @miss_tracker&.call(:client_restrictions, client_id)
      preload([client_id])
      answers[client_id]
    end
  end
end
