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

  # A shorter query can pass MIN_SIMILARITY by sharing only its first two letters with a title word, as
  # "food" does with "for".
  MIN_SIMILAR_QUERY_LENGTH = 5

  # The target of a markdown link, after its text
  LINK_TARGET = /(?<=\])\([^)]*\)/

  # Raw SQL because the entries aren't in a table, so there is no model or Arel table to query.
  ENTRIES_SQL = <<~SQL
    jsonb_to_recordset(:entries::jsonb)
      AS entries(slug text, title text, summary text, search_terms text, body text)
  SQL

  # Entries with every word in the title come first, then those with every word in the title, summary and
  # search terms together. The rank only orders entries within those groups, because ts_rank adds up repeated matches,
  # so a body that repeats the words can outrank a title.
  #
  # plainto_tsquery requires every word and has no operators, so nothing a user types leaves entries out.
  FULL_TEXT_SQL = <<~SQL.freeze
    WITH documents AS (
      SELECT
        entries.slug,
        setweight(to_tsvector('english', entries.title), 'A') AS title,
        setweight(to_tsvector('english', entries.summary), 'B') AS summary,
        setweight(to_tsvector('english', entries.search_terms), 'B') AS search_terms,
        setweight(to_tsvector('english', entries.body), 'C') AS body
      FROM #{ENTRIES_SQL}
    )
    SELECT documents.slug
    FROM documents
    CROSS JOIN plainto_tsquery('english', :query) AS search_query
    WHERE (documents.title || documents.summary || documents.search_terms || documents.body) @@ search_query
    ORDER BY
      documents.title @@ search_query DESC,
      (documents.title || documents.summary || documents.search_terms) @@ search_query DESC,
      ts_rank(
        documents.title || documents.summary || documents.search_terms || documents.body,
        search_query
      ) DESC,
      documents.slug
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

  # Best match first. Falls back to similar spellings only when no entry contains the words and the whole
  # query is at least MIN_SIMILAR_QUERY_LENGTH characters.
  def results(query)
    # Postgres text can't contain null bytes
    query = separate_words(query.to_s.delete("\0")).strip
    return [] if query.blank? || @entries.empty?

    slugs = matching_slugs(FULL_TEXT_SQL, query: query)
    try_similar = slugs.empty? && query.length >= MIN_SIMILAR_QUERY_LENGTH
    slugs = matching_slugs(SIMILAR_SQL, query: query, min_similarity: MIN_SIMILARITY) if try_similar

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
        title: separate_words(entry.title),
        summary: separate_words(entry.summary),
        search_terms: separate_words(entry.search_terms.join(' ')),
        body: searchable_body(entry.body),
      }
    end.to_json
  end

  # Link targets are left out because readers don't see them, and their folder names would match searches.
  def searchable_body(body)
    text = Kb::Callout.strip_markers(body)
    separate_words(text.gsub(LINK_TARGET, ''))
  end

  # Postgres reads "APR/CAPER" as one file path, and requires "sign-in" to be hyphenated in the entry too.
  # Applied to both the entries and the query, so that each word matches by itself.
  def separate_words(text)
    text.to_s.tr('/-', ' ')
  end
end
