###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'

RSpec.describe SentryEventFilter do
  subject(:filter) { described_class.new(['password', 'token', 'api_key', 'secret', 'medicaid']) }

  def build_event(tags: {}, extra: {}, contexts: {}, user: {})
    event = Sentry::ErrorEvent.new(configuration: Sentry::Configuration.new)
    event.tags = tags
    event.extra = extra
    event.contexts = contexts
    event.user = user
    event
  end

  def add_breadcrumb(event, category, data, message: nil)
    event.breadcrumbs ||= Sentry::BreadcrumbBuffer.new
    event.breadcrumbs.record(Sentry::Breadcrumb.new(category: category, data: data, message: message))
    event
  end

  def filtered_breadcrumb(category, data, message: nil)
    filter.call(add_breadcrumb(build_event, category, data, message: message), {}).breadcrumbs.peek
  end

  def filtered_sql(sql)
    filtered_breadcrumb('sql.active_record', { sql: sql, name: 'Client Load' }).data[:sql]
  end

  def filtered_text(text)
    event = build_event
    event.message = text
    filter.call(event, {}).message
  end

  # An event that also holds the exception's source lines, so its message must be generated
  def error_event(message, **event_attributes)
    raise ActiveRecord::StatementInvalid, message
  rescue ActiveRecord::StatementInvalid => e
    event = build_event(**event_attributes)
    event.add_exception_interface(e, mechanism: Sentry::Mechanism.new)
    event
  end

  def random_name
    "zz#{SecureRandom.alphanumeric(10).downcase}"
  end

  def random_ssn
    "9#{SecureRandom.random_number(10**7...10**8)}"
  end

  describe '#call' do
    it 'redacts sensitive values (including nested) across tags, extra, contexts, and user while preserving safe ones' do
      event = build_event(
        tags: { environment: 'production', password: 'tag-secret' },
        extra: { request_id: 'abc-123', token: 'extra-secret' },
        contexts: { runtime: { name: 'ruby', password: 'nested-secret' }, api_key: 'context-secret' },
        user: { id: 42, secret: 'user-secret' },
      )

      result = filter.call(event, {})

      expect(result.tags).to eq(environment: 'production', password: '[FILTERED]')
      expect(result.extra).to eq(request_id: 'abc-123', token: '[FILTERED]')
      expect(result.contexts).to eq(
        runtime: { name: 'ruby', password: '[FILTERED]' },
        api_key: '[FILTERED]',
      )
      expect(result.user).to eq(id: 42, secret: '[FILTERED]')
    end

    it 'returns the same Sentry::ErrorEvent object rather than a Hash or copy' do
      event = build_event
      result = filter.call(event, {})

      expect(result).to equal(event)
      expect(result).to be_a(Sentry::ErrorEvent)
    end

    it 'redacts sensitive request headers while preserving safe ones' do
      event = build_event
      event.rack_env = {
        'REQUEST_METHOD' => 'POST',
        'PATH_INFO' => '/x',
        'HTTP_X_PASSWORD' => 'header-secret',
        'HTTP_X_TRACE_ID' => 'trace-1',
      }

      result = filter.call(event, {})

      expect(result.request.headers['X-Password']).to eq('[FILTERED]')
      expect(result.request.headers['X-Trace-Id']).to eq('trace-1')
    end

    it 'keeps the structure and record IDs of a Hash request body and filters its other values' do
      event = build_event
      event.rack_env = { 'REQUEST_METHOD' => 'POST', 'PATH_INFO' => '/x' }
      event.request.data = { 'client_id' => '12345', 'q' => 'Smith', 'password' => 'form-secret' }

      result = filter.call(event, {})

      expect(result.request.data).to eq('client_id' => '12345', 'q' => '[FILTERED]', 'password' => '[FILTERED]')
    end

    it 'filters a String request body, the query string and cookies' do
      event = build_event
      event.rack_env = { 'REQUEST_METHOD' => 'POST', 'PATH_INFO' => '/x' }
      event.request.data = '{"last_name":"Smith"}'
      event.request.query_string = 'q=Smith'
      event.request.cookies = { 'q' => 'Smith' }

      request = filter.call(event, {}).request

      expect(request.data).to eq('[FILTERED]')
      expect(request.query_string).to be_nil
      expect(request.cookies).to be_nil
      expect(request.method).to eq('POST')
    end

    it 'does not raise and leaves request nil for events with no associated request (e.g. background jobs)' do
      event = build_event(extra: { token: 'extra-secret' })
      expect(event.request).to be_nil

      result = filter.call(event, {})

      expect(result.request).to be_nil
      expect(result.extra).to eq(token: '[FILTERED]')
    end
  end

  describe 'SQL in breadcrumbs' do
    hex = '0123456789abcdef0123456789ABCDEF'
    uuid = '01234567-89ab-cdef-0123-456789abcdef'

    {
      'filters a quoted value and keeps identifiers' =>
        [%q(SELECT "Client".* FROM "Client" WHERE "Client"."LastName" = 'Smith'), 'SELECT "Client".* FROM "Client" WHERE "Client"."LastName" = ?'],
      'keeps numbers that do not have nine digits' =>
        ['"Client"."id" = 12345678 OR "Client"."id" = 1234567890 LIMIT 25', '"Client"."id" = 12345678 OR "Client"."id" = 1234567890 LIMIT 25'],
      'filters a number with nine digits' =>
        ['"Client"."id" = 900112222 OR "Client"."SSN" = 900112222', '"Client"."id" = ? OR "Client"."SSN" = ?'],
      'keeps hex, UUID and numeric values compared with an ID column' =>
        [%(e."PersonalID" = '#{hex}' AND e.client_id = '#{uuid}' AND id = '0042'), %(e."PersonalID" = '#{hex}' AND e.client_id = '#{uuid}' AND id = '0042')],
      'filters any other value compared with an ID column' =>
        [%q("PersonalID" = 'Smith' OR "PersonalID" = '900112222' OR "PersonalID" = '1980-01-02'), '"PersonalID" = ? OR "PersonalID" = ? OR "PersonalID" = ?'],
      'checks each value of a list' =>
        [%q("id" IN (5, 900112222, 7) AND "PersonalID" IN ('12', 'Smith', '34')), %q("id" IN (5, ?, 7) AND "PersonalID" IN ('12', ?, '34'))],
      'filters numeric strings compared with other columns' =>
        [%q("SSN" = '1234' OR "SSN" ILIKE '%1234' OR ids."value" = '555'), '"SSN" = ? OR "SSN" ILIKE ? OR ids."value" = ?'],
      'keeps hex, UUID and numeric values matched with an ID column by LIKE' =>
        [%(e."PersonalID" ILIKE '#{hex}' OR "PersonalID" LIKE '#{uuid}' OR "PersonalID" ilike '1234'), %(e."PersonalID" ILIKE '#{hex}' OR "PersonalID" LIKE '#{uuid}' OR "PersonalID" ilike '1234')],
      'filters text, wildcards and nine digits matched with an ID column by LIKE' =>
        [%q("PersonalID" ILIKE '%2222' OR "PersonalID" LIKE '2222%' OR "PersonalID" ILIKE 'Smith' OR "PersonalID" ILIKE '900112222'), '"PersonalID" ILIKE ? OR "PersonalID" LIKE ? OR "PersonalID" ILIKE ? OR "PersonalID" ILIKE ?'],
      'filters values after an ID column when the comparison is not =, IN or LIKE' =>
        [%q("PersonalID" != '1234' OR "id" > '1234' OR "id" ~ '1234'), '"PersonalID" != ? OR "id" > ? OR "id" ~ ?'],
      'filters a value compared with a function call or a row' =>
        [%q(RIGHT("SSN", 4) = '1234' OR ("id", "SSN") IN ((1, '1234'))), 'RIGHT("SSN", 4) = ? OR ("id", "SSN") IN ((1, ?))'],
      'filters values in a subquery compared with an ID column' =>
        [%q("id" IN (SELECT "client_id" FROM "names" WHERE "last" = '1234')), '"id" IN (SELECT "client_id" FROM "names" WHERE "last" = ?)'],
      'filters a value that follows a kept ID' =>
        [%q("PersonalID" = '12' || '1234'), %q("PersonalID" = '12' || ?)],
      'filters inserted values' =>
        [%q(INSERT INTO "ids" ("client_id", "value") VALUES (5, '12345')), 'INSERT INTO "ids" ("client_id", "value") VALUES (5, ?)'],
      'filters values compared with a sensitive ID column' =>
        [%q("medicaid_id" = '12345'), '"medicaid_id" = ?'],
      'filters a value with a doubled quote' =>
        [%q("LastName" = 'O''Brien' AND "id" = 5), '"LastName" = ? AND "id" = 5'],
      'filters escape strings' =>
        [%q("LastName" = E'O\'Brien' AND "id" = 5), '"LastName" = ? AND "id" = 5'],
      'reads a backslash as an escape only in an escape string' =>
        [%q("LastName" LIKE'a\' AND "FirstName" = 'Ann'), '"LastName" LIKE? AND "FirstName" = ?'],
      'filters dollar-quoted strings' =>
        [%q("LastName" = $$O'Brien$$ OR "LastName" = $t$a $$ b$t$ OR "id" = 5), '"LastName" = ? OR "LastName" = ? OR "id" = 5'],
      'drops comments' =>
        [%(SELECT 1 -- it's Smith\nFROM "Client" /* it's Smith */ WHERE "id" = 5), %(SELECT 1 \nFROM "Client"  WHERE "id" = 5)],
      'keeps bind markers, column aliases and quotes inside identifiers' =>
        [%q(SELECT t0_r1, "O'Brien" FROM x WHERE a = $1 AND b = 'Ann'), %q(SELECT t0_r1, "O'Brien" FROM x WHERE a = $1 AND b = ?)],
      'drops the rest of a statement after an unterminated quote' =>
        [%q("id" = 5 AND "PersonalID" = '1234), '"id" = 5 AND "PersonalID" = ?'],
      'filters JSON keys and arrays' =>
        ["data->>'name' = 'Ann' AND x = ANY(ARRAY['Bo', 'Cy'])", 'data->>? = ? AND x = ANY(ARRAY[?, ?])'],
    }.each do |description, (sql, expected)|
      it description do
        expect(filtered_sql(sql)).to eq(expected)
      end
    end

    it 'keeps the first 4 KB of a statement and filters a value cut at the limit' do
      start = %q(SELECT 1 FROM "Client" WHERE "LastName" = ')
      sql = "#{start}#{'Smith ' * 2_000}' AND 1 = 1"

      expect(filtered_sql(sql)).to eq('SELECT 1 FROM "Client" WHERE "LastName" = ?...')
    end

    it 'drops a number cut at the limit' do
      # The limit falls after eight of the nine digits
      padding = ' ' * (4_096 - '"id" = '.size - 8)

      expect(filtered_sql(%("id" = #{padding}900112222 AND 1 = 1))).to eq(%("id" = #{padding}...))
    end
  end

  describe 'breadcrumbs' do
    it 'filters request params, keeping their structure, IDs and routing values' do
      params = {
        'controller' => 'hmis/graphql', 'action' => 'execute', 'operationName' => 'SearchClients', 'page' => '2',
        'id' => '12345', 'clientId' => 67, 'project_ids' => ['5', '900112222', 'Smith'], 'personal_id' => 'a' * 32,
        'variables' => { 'input' => { 'textSearch' => 'Smith', 'dob' => '1980-01-02', 'exact' => true, 'limit' => 25, 'first' => nil, 'ssn_id' => '1234' } },
        'Smith, Ann' => ''
      }

      data = described_class.new([:ssn]).call(
        add_breadcrumb(build_event, 'process_action.action_controller', { controller: 'Hmis::GraphqlController', params: params, status: 500 }), {}
      ).breadcrumbs.peek.data

      expect(data).to eq(
        controller: 'Hmis::GraphqlController',
        status: 500,
        params: {
          'controller' => 'hmis/graphql', 'action' => 'execute', 'operationName' => 'SearchClients', 'page' => '2',
          'id' => '12345', 'clientId' => 67, 'project_ids' => ['5', '[FILTERED]', '[FILTERED]'], 'personal_id' => 'a' * 32,
          'variables' => {
            'input' => {
              'textSearch' => '[FILTERED]', 'dob' => '[FILTERED]', 'exact' => true, 'limit' => '[FILTERED]', 'first' => nil, 'ssn_id' => '[FILTERED]'
            },
          },
          '[FILTERED]' => ''
        },
      )
    end

    it 'filters records in mailer params' do
      data = filtered_breadcrumb('process.action_mailer', { mailer: 'NotifyUser', action: :sent, params: { user: User.new(first_name: 'Ann') } }).data

      expect(data).to eq(mailer: 'NotifyUser', action: :sent, params: { user: '[FILTERED]' })
    end

    it 'drops the query string and fragment from paths and URLs' do
      expect(filtered_breadcrumb('start_processing.action_controller', { path: '/clients/5?q=Ann Smith' }).data).to eq(path: '/clients/5')
      expect(filtered_breadcrumb('redirect_to.action_controller', { location: 'https://hmis.test/clients#Smith' }).data).to eq(location: 'https://hmis.test/clients')
      expect(filtered_breadcrumb('net.http', { url: 'https://api.test/x?q=Smith', method: 'GET', status: 200, body: 'Smith', query: 'q=Smith' }).data).
        to eq(url: 'https://api.test/x', method: 'GET', status: 200, body: '[FILTERED]', query: '[FILTERED]')
    end

    it 'applies the key filter to data but keeps middleware names' do
      data = described_class.new([:middle, :token]).call(
        add_breadcrumb(build_event, 'x', { middleware: 'Rack::Runtime', middle_name: 'Ann', token: 'abc' }), {}
      ).breadcrumbs.peek.data

      expect(data).to eq(middleware: 'Rack::Runtime', middle_name: '[FILTERED]', token: '[FILTERED]')
    end

    it 'filters messages and drops data that is not a Hash' do
      crumb = filtered_breadcrumb('custom', 'Smith', message: 'saved 900-11-2222')

      expect(crumb.message).to eq('saved [FILTERED]')
      expect(crumb.data).to eq({})
      expect(crumb.category).to eq('custom')
    end

    it 'does not change the params or breadcrumbs passed to it' do
      params = { 'q' => 'Smith', 'nested' => { 'names' => ['Ann'] } }
      event = add_breadcrumb(build_event, 'start_processing.action_controller', { params: params })
      buffer = event.breadcrumbs

      result = filter.call(event, {})

      expect(result.breadcrumbs.peek.data[:params]).to eq('q' => '[FILTERED]', 'nested' => { 'names' => ['[FILTERED]'] })
      expect(params).to eq('q' => 'Smith', 'nested' => { 'names' => ['Ann'] })
      expect(buffer.peek.data[:params]).to equal(params)
    end
  end

  describe 'free text' do
    {
      'SSN with dashes' => ['a 900-11-2222.', 'a [FILTERED].'],
      'SSN with spaces' => ['a 900 11 2222', 'a [FILTERED]'],
      'SSN with dots' => ['a 900.11.2222', 'a [FILTERED]'],
      'SSN without separators' => ['ssn=900112222, next', 'ssn=[FILTERED], next'],
      'ISO date' => ['born 1980-01-02', 'born [FILTERED]'],
      'US date' => ['born 1/2/1980', 'born [FILTERED]'],
      'midnight timestamp' => ['born 1980-01-02 00:00:00 UTC', 'born [FILTERED]'],
      'midnight ISO timestamp' => ['born 1980-01-02T00:00:00.000Z', 'born [FILTERED]'],
      'long date' => ['born Tue, 01 Jan 1980', 'born [FILTERED]'],
      'long midnight timestamp' => ['born Tue, 01 Jan 1980 00:00:00.000000000 UTC +00:00', 'born [FILTERED]'],
      'query string inside a sentence' => ['GET https://api.test/x?q=Smith failed', 'GET https://api.test/x failed'],
      'conditions of a missing record' =>
        [%q(Couldn't find Client with 'id'=5 [WHERE "Client"."LastName" = 'Smith']), %q(Couldn't find Client with 'id'=5 [WHERE "Client"."LastName" = ?])],
    }.each do |description, (text, expected)|
      it "filters: #{description}" do
        expect(filtered_text(text)).to eq(expected)
      end
    end

    it 'leaves timestamps, UUIDs, git SHAs, trace ids, record IDs and backtraces unchanged' do
      [
        '2026-12-23 10:11:12 UTC', '2026-12-23T10:11:12.123456789Z', '2026-12-23 00:00:05', 'Wed, 23 Dec 2026 10:11:12.000000000 UTC +00:00',
        '01234567-1234-1234-1234-123456789012', '2a61c8d486aa7ffc73861fb349501aa2e00a0832', 'client 12345678', 'client 1234567890',
        "/app/models/client.rb:12:in 'Client#name'", ["/app/models/client.rb:12:in 'Client#name'", "/app/x_20261223.rb:900:in 'block in X#y'"].to_s
      ].each { |text| expect(filtered_text(text)).to eq(text) }
    end

    it 'keeps job ids, trace ids, connection ids and timestamps that look like other values' do
      kept = {
        trace: { trace_id: '1' * 32, span_id: '900112222' },
        job: { job_id: '900112222', provider_job_id: 900_112_222, connection_id: 900_112_222, locked_by: 'host:900112222', run_at: '2026-12-23 00:00:00' },
      }

      result = filter.call(build_event(contexts: kept, tags: { 'delayed_job.id' => '900112222', request_id: '900112222' }), {})

      expect(result.contexts).to eq(kept)
      expect(result.tags).to eq('delayed_job.id' => '900112222', request_id: '900112222')
    end

    it 'removes the rejected value from a Postgres input error and keeps the type name' do
      value = random_name
      event = error_event(%(PG::InvalidDatetimeFormat: ERROR:  invalid input syntax for type date: "#{value}"\nLINE 1: ... "DOB" = '#{value}'\n        ^))

      exception = filter.call(event, {}).exception.values.first

      expect(exception.value).to eq('PG::InvalidDatetimeFormat: ERROR:  invalid input syntax for type date: "[FILTERED]"')
      expect(exception.type).to eq('ActiveRecord::StatementInvalid')
      expect(event.to_h.to_json).not_to include(value)
    end

    {
      'DETAIL' => "DETAIL:  Key (last)=(Ann\nSmith) already exists.",
      'CONTEXT' => 'CONTEXT:  COPY clients, line 1, column last: "Smith"',
      'QUERY' => "QUERY:  SELECT 'Smith'",
      'HINT' => 'HINT:  Try Smith',
      'LINE' => "LINE 12: WHERE last = 'Smith'",
    }.each do |label, section|
      it "cuts a Postgres error from #{label} to the end" do
        text = %(PG::UniqueViolation: ERROR:  duplicate key value violates unique constraint "names_last"\n)

        expect(filtered_text("#{text}#{section}\nSmith")).to eq(text.strip)
      end
    end

    it 'removes the value Postgres rejects before the end of a message' do
      expect(filtered_text('PG::NumericValueOutOfRange: ERROR:  value "90011222233" is out of range for type integer')).
        to eq('PG::NumericValueOutOfRange: ERROR:  value "[FILTERED]" is out of range for type integer')
    end

    it 'removes a search term from the exception, message and contexts when the same request sent it' do
      term = random_name
      event = error_event("no match for #{term.upcase} in Client", contexts: { errorInfo: { message: "failed: #{term}" } })
      event.message = "searched #{term}"
      add_breadcrumb(event, 'start_processing.action_controller', { controller: 'ClientsController', params: { 'q' => term } })

      result = filter.call(event, {})

      expect(result.exception.values.first.value).to start_with('no match for [FILTERED] in Client')
      expect(result.message).to eq('searched [FILTERED]')
      expect(result.contexts).to eq(errorInfo: { message: 'failed: [FILTERED]' })
      expect(result.to_h.to_json.downcase).not_to include(term)
      expect(result.breadcrumbs.peek.data[:controller]).to eq('ClientsController')
    end

    it 'keeps a message that does not contain a search term as a whole word' do
      event = add_breadcrumb(build_event, 'start_processing.action_controller', { params: { 'q' => 'ann', 'sort' => 'to' } })
      event.message = 'planned to import the annex'

      expect(filter.call(event, {}).message).to eq('planned to import the annex')
    end

    it 'filters invalid UTF-8 without losing the event' do
      expect(filtered_text("bad \xFF 900-11-2222")).to eq("bad \uFFFD [FILTERED]")
      expect(filtered_sql("\"LastName\" = 'Sm\xFFith' AND \"id\" = 5")).to eq('"LastName" = ? AND "id" = 5')
      expect(filtered_text("bad \xFF 900-11-2222".b)).to eq("bad \uFFFD [FILTERED]")
    end
  end

  describe 'extra, contexts, tags and headers' do
    it 'drops the query string from a path or URL' do
      event = build_event(
        extra: { path: '/clients?q=Smith', nested: [{ page: 'https://hmis.test/a?q=Ann Smith' }] },
        contexts: { page: { from: '/clients/5#Smith' } },
        tags: { 'hmis.route': '/client/:id?q=Smith' },
      )
      event.rack_env = {
        'REQUEST_METHOD' => 'GET',
        'PATH_INFO' => '/x',
        'HTTP_REFERER' => 'https://hmis.test/clients?q=Smith',
        'HTTP_X_ORIGINAL_URL' => '/clients?q=Smith',
        'HTTP_USER_AGENT' => 'Mozilla/5.0 (X11) Chrome/140.0.0.0',
      }

      result = filter.call(event, {})

      expect(result.extra).to eq(path: '/clients', nested: [{ page: 'https://hmis.test/a' }])
      expect(result.contexts).to eq(page: { from: '/clients/5' })
      expect(result.tags).to eq('hmis.route': '/client/:id')
      expect(result.request.headers).to include(
        'Referer' => 'https://hmis.test/clients', 'X-Original-Url' => '/clients', 'User-Agent' => 'Mozilla/5.0 (X11) Chrome/140.0.0.0',
      )
    end

    it 'filters a Date, a nine-digit integer and a record, and keeps other scalars' do
      time = Time.utc(2026, 12, 23, 10)
      event = build_event(
        extra: {
          date: Date.new(1980, 1, 2), number: 900_112_222, record: User.new(first_name: 'Ann'),
          id: 12_345, ratio: 0.5, flag: true, none: nil, kind: :client, time: time, zoned: time.in_time_zone('Hawaii')
        },
      )

      expect(filter.call(event, {}).extra).to eq(
        date: '[FILTERED]', number: '[FILTERED]', record: '[FILTERED]',
        id: 12_345, ratio: 0.5, flag: true, none: nil, kind: :client, time: time, zoned: time.in_time_zone('Hawaii')
      )
    end

    it 'filters values nested too deeply to read' do
      cyclic = {}
      cyclic[:self] = cyclic

      expect(filter.call(build_event(extra: cyclic), {}).extra.to_json).to end_with('"[FILTERED]"' + '}' * 10)
    end
  end

  describe 'job payloads' do
    it 'drops the handler and filters arguments other than IDs, class names and report dates' do
      event = build_event(
        contexts: {
          'Delayed-Job': { id: '42', attempts: 2, job_class: 'ReportJob', handler: 'last_name: Smith', last_error: "bad\nPG::Error: ERROR:  x\nDETAIL:  Smith" },
          'Active-Job': {
            job_class: 'ReportJob',
            arguments: [
              5, 900_112_222, true, nil, 'Smith', 'Reports::Apr', 'gid://app/Client/5',
              { 'client_id' => '12', 'name' => 'Ann', 'start_date' => '2026-01-01', 'dob' => '1980-01-02',
                'end' => { '_aj_serialized' => 'ActiveJob::Serializers::DateSerializer', 'value' => '2026-02-01' } }
            ],
          },
        },
      )

      expect(filter.call(event, {}).contexts).to eq(
        'Delayed-Job': { id: '42', attempts: 2, job_class: 'ReportJob', handler: '[FILTERED]', last_error: "bad\nPG::Error: ERROR:  x" },
        'Active-Job': {
          job_class: 'ReportJob',
          arguments: [
            5, '[FILTERED]', true, nil, '[FILTERED]', 'Reports::Apr', 'gid://app/Client/5',
            { 'client_id' => '12', 'name' => '[FILTERED]', 'start_date' => '2026-01-01', 'dob' => '[FILTERED]',
              'end' => { '_aj_serialized' => 'ActiveJob::Serializers::DateSerializer', 'value' => '2026-02-01' } }
          ],
        },
      )
    end
  end

  describe 'when filtering fails' do
    it 'sends the exception class without details' do
      term = random_name
      event = error_event(
        "failed for #{term}",
        tags: { client: 'qa', service: 'backend', note: term },
        extra: { note: term }, contexts: { note: { a: term }, trace: { trace_id: 'abc', span_id: 'def', description: term } }, user: { id: term }
      )
      event.rack_env = { 'REQUEST_METHOD' => 'GET', 'PATH_INFO' => "/#{term}", 'HTTP_X_NOTE' => term }
      event.message = term
      event.transaction = term
      event.fingerprint = [term]
      event.dynamic_sampling_context = { 'transaction' => term }
      event.release = 'abc123'
      add_breadcrumb(event, 'x', { note: term })
      event.breadcrumbs.buffer << Object.new

      result = filter.call(event, {})

      expect(result).to equal(event)
      expect(result.to_h.to_json).not_to include(term)
      expect(result.dynamic_sampling_context).to be_nil
      expect(result.release).to eq('abc123')
      expect(result.tags).to eq(client: 'qa', service: 'backend', event_filter: 'failed')
      expect(result.contexts).to eq(trace: { trace_id: 'abc', span_id: 'def' })
      expect(result.exception.values.first).to have_attributes(type: 'ActiveRecord::StatementInvalid', value: '[FILTERED]')
      expect(result.exception.values.first.stacktrace.frames).not_to be_empty
    end
  end

  describe '.install' do
    include_context 'sentry capture'

    before { Sentry.configuration.traces_sample_rate = 1.0 }

    it 'filters error events' do
      name = random_name
      Sentry.capture_message('failed', extra: { last_name: name, client_id: 12 })

      expect(sentry_events.sole).to be_a(Sentry::ErrorEvent)
      expect(sentry_events.sole.extra).to eq(last_name: '[FILTERED]', client_id: 12)
    end

    it 'filters transaction events' do
      name = random_name
      transaction = Sentry.start_transaction(name: '/clients', op: 'http.server')
      transaction.with_child_span(op: 'db.sql.active_record', description: %("LastName" = '#{name}' AND "id" = 5)) { nil }
      transaction.with_child_span(op: 'db.sql.active_record', description: "SELECT #{'1, ' * 1_000}") { nil }
      transaction.with_child_span(op: 'db.redis', description: 'GET client-5') { nil }
      transaction.with_child_span(op: 'http.client', description: "GET https://api.test/x?q=#{name}") do |span|
        span.set_data('url', "https://api.test/x?q=#{name}")
        span.set_data('http.query', "q=#{name}")
      end
      Sentry.with_scope do |scope|
        scope.add_breadcrumb(Sentry::Breadcrumb.new(category: 'sql.active_record', data: { sql: "SELECT '#{name}'" }))
        transaction.finish
      end

      event = sentry_events.sole

      expect(event).to be_a(Sentry::TransactionEvent)
      expect(event.to_h.to_json).not_to include(name)
      sql, long_sql, redis, http = event.spans
      expect(sql[:description]).to eq('"LastName" = ? AND "id" = 5')
      expect(long_sql[:description].bytesize).to be_between(1_000, 1_027)
      expect(redis[:description]).to eq('GET client-5')
      expect(http).to include(description: 'GET https://api.test/x', data: { 'url' => 'https://api.test/x', 'http.query' => '[FILTERED]' })
      expect(sql[:trace_id]).to eq(transaction.trace_id)
      expect(event.breadcrumbs.peek.data).to eq(sql: 'SELECT ?')
    end

    it 'sends a transaction without details when filtering it fails' do
      name = random_name
      transaction = Sentry.start_transaction(name: name, op: 'http.server')
      transaction.with_child_span(op: 'x', description: name) { nil }
      Sentry.with_scope do |scope|
        scope.breadcrumbs.buffer << Object.new
        transaction.finish
      end

      event = sentry_events.sole

      expect(event.to_h.to_json).not_to include(name)
      expect(event.spans).to eq([])
      expect(event.contexts).to eq(trace: { trace_id: transaction.trace_id, span_id: transaction.span_id })
      expect(event.tags).to eq(event_filter: 'failed')
    end
  end
end
