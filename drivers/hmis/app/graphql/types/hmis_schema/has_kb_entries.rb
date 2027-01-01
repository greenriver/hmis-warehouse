###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

module Types
  module HmisSchema
    # Knowledge base queries. Any signed-in HMIS user can read any entry, so there are no permission checks.
    # Leaving entries out of lists is about relevance, not access.
    # @see docs/features/warehouse/kb.md
    module HasKbEntries
      extend ActiveSupport::Concern

      # One library per query, because each instance parses every entry
      def self.library_for(context)
        context[:kb_library] ||= ::Kb::Library.new(portal: ::Kb::Entry::HMIS_PORTAL)
      end

      included do
        field :kb_topic, [HmisSchema::KbEntry], null: false, description: 'Listed knowledge base entries for the topics, in topic order. Unknown topics match nothing' do
          argument :topics, [String], required: true
        end

        field :kb_categories, [HmisSchema::KbCategory], null: false, description: 'Top-level knowledge base categories, in display order'

        field :kb_category, HmisSchema::KbCategory, null: true, description: 'Top-level knowledge base category. Null if it is unknown or has no listed entries' do
          argument :path, String, required: true
        end

        field :kb_search, [HmisSchema::KbEntry], null: false, description: 'Listed knowledge base entries that match the text, best match first' do
          argument :query, String, required: true
        end

        field :kb_entry, HmisSchema::KbEntry, null: true, description: 'Knowledge base entry by slug, including entries that are not listed. Null if unknown' do
          argument :slug, String, required: true
        end
      end

      def kb_topic(topics:)
        kb_library.for_topics(topics)
      end

      def kb_categories
        kb_library.categories
      end

      def kb_category(path:)
        kb_library.find_category(path)
      end

      def kb_search(query:)
        kb_library.search(query)
      end

      def kb_entry(slug:)
        kb_library.find_by_slug(slug)
      end

      private

      def kb_library
        HasKbEntries.library_for(context)
      end
    end
  end
end
