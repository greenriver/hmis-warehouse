###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Hmis::Form::FormProcessor, '.ensure_definition_id_index!' do
  # CREATE INDEX CONCURRENTLY can't run inside the per-example transaction, so this group manages
  # the index itself: it drops it first, then rebuilds it afterwards, leaving the test database as
  # structure.sql defines it.
  self.use_transactional_tests = false

  let(:connection) { described_class.connection }
  let(:index_name) { described_class::DEFINITION_ID_INDEX_NAME }

  def index_validity
    connection.select_value(<<~SQL)
      SELECT i.indisvalid FROM pg_index i JOIN pg_class c ON c.oid = i.indexrelid
      WHERE c.relname = #{connection.quote(index_name)}
    SQL
  end

  def index_oid
    connection.select_value("SELECT #{connection.quote(index_name)}::regclass::oid")
  end

  def mark_index_invalid
    connection.execute("UPDATE pg_index SET indisvalid = false WHERE indexrelid = #{connection.quote(index_name)}::regclass")
  end

  def skip_unless_superuser
    is_superuser = connection.select_value('SELECT rolsuper FROM pg_roles WHERE rolname = current_user')
    skip 'marking an index invalid requires a superuser' unless is_superuser
  end

  before { connection.remove_index(:hmis_form_processors, name: index_name, if_exists: true) }
  after { described_class.ensure_definition_id_index! }

  it 'builds the definition_id, id index when it is missing' do
    statements = captured_sql { described_class.ensure_definition_id_index! }

    expect(index_validity).to be(true)
    expect(statements).to include(a_string_including('CREATE INDEX CONCURRENTLY'))
    expect(connection.select_value("SELECT pg_get_indexdef(#{connection.quote(index_name)}::regclass)")).to eq(
      "CREATE INDEX #{index_name} ON public.hmis_form_processors USING btree (definition_id, id)",
    )
  end

  it 'leaves an existing valid index in place' do
    described_class.ensure_definition_id_index!

    expect { described_class.ensure_definition_id_index! }.not_to(change { index_oid })
  end

  it 'rebuilds an invalid index left by a failed concurrent build' do
    skip_unless_superuser
    described_class.ensure_definition_id_index!
    mark_index_invalid

    statements = captured_sql { described_class.ensure_definition_id_index! }

    expect(index_validity).to be(true)
    expect(statements).to include(a_string_including('DROP INDEX CONCURRENTLY'), a_string_including('CREATE INDEX CONCURRENTLY'))
  end

  # Holds the lock a concurrent index build takes from a second connection until the block returns.
  def with_build_lock_held
    locked = Queue.new
    release = Queue.new
    holder = Thread.new do
      GrdaWarehouseBase.connection_pool.with_connection do |other|
        other.transaction do
          other.execute('LOCK TABLE hmis_form_processors IN SHARE UPDATE EXCLUSIVE MODE')
          locked << true
          release.pop
        end
      end
    end
    expect(locked.pop(timeout: 10)).to be(true)
    yield
  ensure
    release&.push(true)
    holder&.join
  end

  def captured_sql(&block)
    statements = []
    callback = ->(*, payload) { statements << payload[:sql] }
    ActiveSupport::Notifications.subscribed(callback, 'sql.active_record', &block)
    statements
  end

  it 'raises and keeps the invalid index while another session holds the lock a concurrent build takes' do
    skip_unless_superuser
    described_class.ensure_definition_id_index!
    mark_index_invalid
    original_oid = index_oid

    with_build_lock_held do
      # Without the guard, DROP INDEX CONCURRENTLY would wait on the held lock; fail instead of hanging.
      connection.execute("SET lock_timeout = '5s'")
      expect { described_class.ensure_definition_id_index! }.to raise_error(described_class::IndexBuildInProgress)
      expect([index_oid, index_validity]).to eq([original_oid, false])
    end
  ensure
    connection.execute('RESET lock_timeout')
  end

  it 'skips a valid index without raising while another session holds the build lock' do
    described_class.ensure_definition_id_index!
    original_oid = index_oid

    with_build_lock_held do
      # A regression that checks the lock before validity would raise here; fail instead of hanging.
      connection.execute("SET lock_timeout = '5s'")
      described_class.ensure_definition_id_index!
      expect([index_oid, index_validity]).to eq([original_oid, true])
    end
  ensure
    connection.execute('RESET lock_timeout')
  end

  it 'raises when the calling role cannot see the lock holder in pg_stat_activity' do
    skip_unless_superuser
    described_class.ensure_definition_id_index!
    mark_index_invalid
    original_oid = index_oid
    role = "idx_spec_#{SecureRandom.hex(4)}"
    connection.execute("CREATE ROLE #{role} NOLOGIN")

    with_build_lock_held do
      connection.execute("SET lock_timeout = '5s'")
      connection.execute("SET ROLE #{role}")
      expect { described_class.ensure_definition_id_index! }.to raise_error(described_class::IndexBuildInProgress)
      connection.execute('RESET ROLE')
      expect([index_oid, index_validity]).to eq([original_oid, false])
    end
  ensure
    connection.execute('RESET ROLE')
    connection.execute('RESET lock_timeout')
    connection.execute("DROP ROLE IF EXISTS #{role}") if role
  end

  it 'is what the :hmis_form_processor_definition_index TaskQueue task runs' do
    expect { Rails.application.config.queued_tasks.fetch(:hmis_form_processor_definition_index).call }.
      to change { index_validity }.from(nil).to(true)
  end
end
