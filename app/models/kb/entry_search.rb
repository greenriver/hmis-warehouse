###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

# Ranks knowledge base entries against what a user typed. Use it through Kb::Library#search.
#
# There is no search index. Each search sends the entries' text to Postgres, which parses and ranks it
# on the spot. That keeps the files as the only copy, with nothing to sync on deploy, and is fast
# enough for a few hundred entries.
#
# When that gets too slow, or search-as-you-type is wanted, the natural replacement is a Postgres table
# with a GIN-indexed tsvector column, refilled from kb/ by db:seed on each deploy. The matching below
# carries over, and callers of Kb::Library#search don't change. Keep applying Kb::Visibility at search
# time, because features can be turned on or off between deploys.
class Kb::EntrySearch
  # From 0 to 1. Lower values forgive more typos but match more unrelated entries.
  MIN_SIMILARITY = 0.4

  # Raw SQL because the entries aren't in a table, so there is no model or Arel table to query.
  ENTRIES_SQL = <<~SQL
    jsonb_to_recordset(:entries::jsonb)
      AS entries(slug text, title text, summary text, body text)
  SQL

  # Weights rank a match in the title highest, then summary and body.
  #
  # plainto_tsquery requires every word and has no operators. websearch_to_tsquery would read the hyphen in
  # "Coordinated entry - referrals" as leaving out entries about referrals.
  FULL_TEXT_SQL = <<~SQL.freeze
    WITH documents AS (
      SELECT
        entries.slug,
        setweight(to_tsvector('english', entries.title), 'A') ||
          setweight(to_tsvector('english', entries.summary), 'B') ||
          setweight(to_tsvector('english', entries.body), 'C') AS content
      FROM #{ENTRIES_SQL}
    )
    SELECT documents.slug
    FROM documents
    CROSS JOIN plainto_tsquery('english', :query) AS search_query
    WHERE documents.content @@ search_query
    ORDER BY ts_rank(documents.content, search_query) DESC, documents.slug
  SQL

  # Compares only titles. Body text has so many words that most typos resemble one.
  SIMILAR_SQL = <<~SQL.freeze
    WITH scores AS (
      SELECT
        entries.slug,
        word_similarity(:query, entries.title) AS score
      FROM #{ENTRIES_SQL}
    )
    SELECT scores.slug
    FROM scores
    WHERE scores.score >= :min_similarity
    ORDER BY scores.score DESC, scores.slug
  SQL

  def initialize(entries)
    @entries = entries
  end

  # Best match first. Falls back to similar spellings only when no entry contains the words.
  def results(query)
    # Postgres text can't contain null bytes
    query = query.to_s.delete("\0").strip
    return [] if query.blank? || @entries.empty?

    slugs = matching_slugs(FULL_TEXT_SQL, query: query).presence ||
      matching_slugs(SIMILAR_SQL, query: query, min_similarity: MIN_SIMILARITY)

    entries_by_slug = @entries.index_by(&:slug)
    entries_by_slug.values_at(*slugs)
  end

  private

  def matching_slugs(sql, **binds)
    statement = ApplicationRecord.sanitize_sql_array([sql, { entries: entries_json, **binds }])
    ApplicationRecord.connection.select_values(statement, 'Kb::EntrySearch')
  end

  def entries_json
    @entries_json ||= @entries.map do |entry|
      {
        slug: entry.slug,
        title: entry.title,
        summary: entry.summary,
        body: Kb::Callout.strip_markers(entry.body),
      }
    end.to_json
  end
end
