###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

module Hmis
  module Tasks
    # One-time rollout of the hmis_form_processors (definition_id, id) index, run by the
    # :hmis_form_processor_definition_index TaskQueue task. It runs outside a deploy because a concurrent
    # build waits for every older transaction, so it can't finish under a deploy's lock_timeout.
    #
    # The migration AddDefinitionIdIndexToHmisFormProcessors builds the same index in development and test.
    # Keep the definitions in sync.
    #
    # DISPOSABLE: once every staging and production database has completed the task, delete this class,
    # its spec, and the TaskQueue entry.
    class BuildFormProcessorDefinitionIndex
      INDEX_NAME = 'index_hmis_form_processors_on_definition_id_and_id'
      INDEX_COLUMNS = [:definition_id, :id].freeze

      class IndexBuildInProgress < StandardError; end

      class << self
        delegate :connection, :table_name, to: 'Hmis::Form::FormProcessor', private: true

        # An invalid index is either a failed build or one still being built, possibly by hand in psql.
        # Dropping one still being built would wait for it to finish and then throw it away, so this raises
        # instead while another backend holds the lock a concurrent build takes on the table. VACUUM and
        # ANALYZE take the same lock and also match, except autovacuum when this role can see backend_type.
        def run!
          validity = index_validity
          return if validity == true

          if validity == false
            raise IndexBuildInProgress, "#{INDEX_NAME} is invalid and #{table_name} is locked by another session" if build_in_progress?

            connection.remove_index(table_name, name: INDEX_NAME, algorithm: :concurrently)
          end

          connection.add_index(table_name, INDEX_COLUMNS, name: INDEX_NAME, algorithm: :concurrently)
        end

        private

        # true (valid), false (invalid), or nil (no such index)
        def index_validity
          connection.select_value(<<~SQL)
            SELECT i.indisvalid
            FROM pg_index i
            JOIN pg_class c ON c.oid = i.indexrelid
            WHERE c.relname = #{connection.quote(INDEX_NAME)}
              AND i.indrelid = #{connection.quote(table_name)}::regclass
          SQL
        end

        # pg_locks is readable by every role; pg_stat_progress_create_index hides other roles' rows.
        # pg_stat_activity.backend_type is NULL for other roles' sessions without pg_read_all_stats,
        # which counts as a build.
        def build_in_progress?
          connection.select_value(<<~SQL)
            SELECT EXISTS (
              SELECT 1
              FROM pg_locks l
              LEFT JOIN pg_stat_activity a ON a.pid = l.pid
              WHERE l.locktype = 'relation'
                AND l.database = (SELECT oid FROM pg_database WHERE datname = current_database())
                AND l.relation = #{connection.quote(table_name)}::regclass
                AND l.mode = 'ShareUpdateExclusiveLock'
                AND l.granted
                AND l.pid <> pg_backend_pid()
                AND a.backend_type IS DISTINCT FROM 'autovacuum worker'
            )
          SQL
        end
      end
    end
  end
end
