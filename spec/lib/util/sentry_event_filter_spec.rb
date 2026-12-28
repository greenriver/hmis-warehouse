###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'
require_relative '../../../drivers/hmis/spec/support/sentry_capture'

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

  describe 'dynamic sampling context' do
    it 'keeps the values of the keys the SDK sets, filters the transaction name and drops other keys' do
      sdk_values = {
        'trace_id' => 'a' * 32, 'sample_rate' => '1.0', 'sample_rand' => '0.123456', 'sampled' => 'true',
        'environment' => 'production', 'release' => 'abc123', 'public_key' => 'b' * 32, 'org_id' => '42'
      }
      context = sdk_values.merge('transaction' => '/clients?q=Smith', 'user_segment' => 'Smith')
      event = build_event
      event.dynamic_sampling_context = context

      result = described_class.new(Rails.application.config.filter_parameters).call(event, {})

      expect(result.dynamic_sampling_context).to eq(sdk_values.merge('transaction' => '/clients'))
      # The SDK shares the hash with the running request
      expect(context).to include('transaction' => '/clients?q=Smith', 'user_segment' => 'Smith')
    end
  end

  describe 'dynamic sampling context from a baggage header' do
    include_context 'sentry capture'

    it 'drops keys the SDK does not set' do
      name = random_name
      app = Sentry::Rack::CaptureExceptions.new(lambda do |_env|
        Sentry.capture_message('failed')
        [200, {}, []]
      end)
      env = Rack::MockRequest.env_for(
        '/clients',
        'HTTP_SENTRY_TRACE' => "#{'a' * 32}-#{'b' * 16}-1",
        'HTTP_BAGGAGE' => "sentry-trace_id=#{'a' * 32},sentry-user_segment=#{name}",
      )

      app.call(env)

      expect(sentry_events.sole.dynamic_sampling_context).to eq('trace_id' => 'a' * 32)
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
      'filters an escape string that ends after a backslash' =>
        [%q("id" = 5 AND "LastName" = E'O\'Brien Smith\\), '"id" = 5 AND "LastName" = ?'],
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

    it 'keeps record IDs under HUD keys' do
      params = { 'PersonalID' => 'a' * 32, 'ProjectID' => '123', 'ID' => 5, 'OrganizationIDs' => ['12', 'Smith', '900112222'] }

      expect(filtered_breadcrumb('process_action.action_controller', { params: params }).data[:params]).
        to eq('PersonalID' => 'a' * 32, 'ProjectID' => '123', 'ID' => 5, 'OrganizationIDs' => ['12', '[FILTERED]', '[FILTERED]'])
    end

    it 'filters an SSN or date in a param name and keeps ordinary names' do
      params = {
        'clients' => { '900-11-2222' => { 'id' => '5' }, '900112222' => '', '1980-01-02' => '', '12' => '', 'client_id' => '7' },
        'q[900-11-2222]' => '', 'client[addresses][0][project_id]' => '8', 'hmis.route:x' => '', id: '9'
      }

      expect(filtered_breadcrumb('process_action.action_controller', { params: params }).data[:params].to_a).to eq(
        [
          ['clients', { '[FILTERED]' => '', '12' => '', 'client_id' => '7' }],
          ['q[[FILTERED]]', ''], ['client[addresses][0][project_id]', '[FILTERED]'], ['hmis.route:x', ''], [:id, '9']
        ],
      )
    end

    it 'ignores spaces around a value when it checks for a record ID' do
      params = { 'client_id' => '12345 ', 'personal_id' => ' 900112222 ' }

      expect(filtered_breadcrumb('process_action.action_controller', { params: params }).data[:params]).
        to eq('client_id' => '12345 ', 'personal_id' => '[FILTERED]')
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
    # The browser filter's test reads the same cases
    shared_cases = JSON.parse(File.read(File.expand_path('../../fixtures/files/sentry_filter_cases.json', __dir__)))

    it 'reads at least one shared case' do
      expect(shared_cases).not_to be_empty
    end

    shared_cases.each do |test_case|
      it "filters SSNs and dates: #{test_case['name']}" do
        expect(filtered_text(test_case['input'])).to eq(test_case['expected'])
      end
    end

    {
      'query string inside a sentence' => ['GET https://api.test/x?q=Smith failed', 'GET https://api.test/x failed'],
      'conditions of a missing record' =>
        [%q(Couldn't find Client with 'id'=5 [WHERE "Client"."LastName" = 'Smith']), %q(Couldn't find Client with 'id'=5 [WHERE "Client"."LastName" = ?])],
    }.each do |description, (text, expected)|
      it "filters: #{description}" do
        expect(filtered_text(text)).to eq(expected)
      end
    end

    it "filters a date and a midnight time in the app's default format" do
      date = Date.new(1980, 1, 2)

      expect(filtered_text("from #{date.to_fs} to #{date.in_time_zone.to_fs}")).to eq('from [FILTERED] to [FILTERED]')
    end

    it 'leaves backtrace lines unchanged' do
      [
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

    it 'removes the text Postgres quotes in a syntax error' do
      expect(filtered_text('PG::SyntaxError: ERROR:  syntax error at or near "Smith"')).
        to eq('PG::SyntaxError: ERROR:  syntax error at or near "[FILTERED]"')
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

    # Filters text with search terms taken from the params of the same request
    def filtered_text_after(params, text, filter: self.filter)
      event = add_breadcrumb(build_event, 'start_processing.action_controller', { params: params })
      event.message = text
      filter.call(event, {}).message
    end

    it 'removes a search term that starts with a shorter one' do
      expect(filtered_text_after({ 'q' => 'Ann', 'name' => 'Ann Smith' }, 'no match for Ann Smith or Ann')).
        to eq('no match for [FILTERED] or [FILTERED]')
    end

    it 'keeps record IDs that the same request sent' do
      hex = 'a1' * 16
      text = "Couldn't find Client with 'id'=12345 or #{hex}"

      expect(filtered_text_after({ 'q' => '12345', 'filters' => { 'project' => [hex, 12_345] } }, text)).to eq(text)
    end

    it 'keeps a record ID that the same request sent with spaces around it' do
      expect(filtered_text_after({ 'textSearch' => '12345 ', 'q' => ' 678' }, "Couldn't load Client 12345 or 678")).
        to eq("Couldn't load Client 12345 or 678")
    end

    it 'keeps a record ID nested under a sensitive key when its own key is an ID and is not sensitive' do
      params = { 'phoneNumbers' => [{ 'id' => '12345', 'value' => '5550100', 'phone_id' => '6789', 'clientId' => 'Smith' }] }

      expect(filtered_text_after(params, 'failed for 12345, 5550100, 6789 and Smith', filter: described_class.new([:phone]))).
        to eq('failed for 12345, [FILTERED], [FILTERED] and [FILTERED]')
    end

    it 'removes a number nested under an SSN or birth date key when its own key is an ID' do
      params = {
        'ssn' => { 'id' => '4321' }, 'dob' => [{ 'id' => '19800102' }], 'birthdate' => { 'value' => { 'id' => '19800103' } },
        'phone' => { 'id' => '12345' }
      }

      expect(filtered_text_after(params, 'failed for 4321, 19800102, 19800103 and 12345', filter: described_class.new([:ssn, :dob, :birthdate, :phone]))).
        to eq('failed for [FILTERED], [FILTERED], [FILTERED] and 12345')
    end

    it 'removes a number sent under a sensitive key' do
      params = { 'input' => { 'ssnSerial' => '6789', 'ssn' => { 'last_four' => [4321] } }, 'client_id' => '1234' }

      expect(filtered_text_after(params, 'no match for 6789 or 4321 in 1234', filter: described_class.new([:ssn]))).
        to eq('no match for [FILTERED] or [FILTERED] in 1234')
    end

    it 'keeps words that the same request sent as an option or routing value' do
      params = {
        'role' => 'ENROLLMENT', 'recordType' => 'Client', 'project_types' => ['shelter'], 'sort' => 'updated', 'sortOrder' => 'OLDEST',
        'direction' => 'desc', 'status' => 'active', 'commit' => 'Save', '_method' => 'patch', 'query' => 'names', 'operationName' => 'Search'
      }
      text = 'enrollment client shelter updated oldest desc active save patch names search'

      expect(filtered_text_after(params, text)).to eq(text)
      expect(filtered_text_after({ 'other' => 'shelter' }, text)).to eq(text.sub('shelter', '[FILTERED]'))
    end

    it 'keeps a namespaced class name that contains a search term' do
      expect(filtered_text_after({ 'q' => 'enrollment' }, "undefined method 'x' for Hmis::Hud::Enrollment, Enrollment::Entry or Enrollment")).
        to eq("undefined method 'x' for Hmis::Hud::Enrollment, Enrollment::Entry or [FILTERED]")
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

    it 'logs the error class and where it was raised, without its message' do
      name = random_name
      hint = Object.new
      hint.define_singleton_method(:fetch) { |*| raise ArgumentError, name }
      logged = []
      allow(Rails.logger).to receive(:error) { |line| logged << line }

      filter.call(build_event, hint)

      expect(logged).to contain_exactly(start_with("SentryEventFilter failed: ArgumentError #{__FILE__}:"))
      expect(logged.sole).not_to include(name)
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
      expect(sentry_payload).not_to include(name)
    end

    # Captures a message inside a request, as the Rack middleware does
    def capture_in_request(message, env)
      Sentry.with_scope do |scope|
        scope.set_rack_env(Rack::MockRequest.env_for('/clients').merge(env))
        yield if block_given?
        Sentry.capture_message(message)
      end
      sentry_events.sole
    end

    it 'removes search terms of the request when its breadcrumb is gone' do
      name = random_name
      params = { 'variables' => { 'input' => { 'lastName' => name, 'ssnSerial' => '6789' } }, 'id' => '1234' }

      event = capture_in_request("no match for #{name} or 6789 in 1234", { 'action_dispatch.request.parameters' => params }) do
        Sentry.add_breadcrumb(Sentry::Breadcrumb.new(category: 'start_processing.action_controller', data: { params: params }))
        100.times { |i| Sentry.add_breadcrumb(Sentry::Breadcrumb.new(category: 'sql.active_record', data: { sql: "SELECT #{i}" })) }
      end

      expect(event.message).to eq('no match for [FILTERED] or [FILTERED] in 1234')
      expect(event.breadcrumbs.members.map(&:category).uniq).to eq(['sql.active_record'])
      expect(sentry_payload).not_to include(name)
    end

    it 'removes search terms of a request that fails before it reaches a controller' do
      env = { 'action_dispatch.request.query_parameters' => { 'q' => 'Smith' }, 'action_dispatch.request.request_parameters' => { 'name' => 'Ann' } }

      expect(capture_in_request('no match for Ann or Smith', env).message).to eq('no match for [FILTERED] or [FILTERED]')
    end

    it 'does not read the body of a request' do
      body = StringIO.new('q=Smith')

      expect(capture_in_request('failed', { 'rack.input' => body, 'REQUEST_METHOD' => 'POST' }).message).to eq('failed')
      expect(body.pos).to eq(0)
    end

    it 'removes search terms of the request from a transaction' do
      name = random_name
      Sentry.with_scope do |scope|
        scope.set_rack_env(Rack::MockRequest.env_for('/clients').merge('action_dispatch.request.parameters' => { 'q' => name }))
        transaction = Sentry.start_transaction(name: '/clients', op: 'http.server')
        transaction.with_child_span(op: 'x', description: "search #{name}") { nil }
        transaction.finish
      end

      expect(sentry_events.sole.spans.sole[:description]).to eq('search [FILTERED]')
    end

    it 'sends an event without details when the request params cannot be read' do
      name = random_name
      unreadable = Object.new
      def unreadable.to_s = raise(ArgumentError)

      event = capture_in_request("no match for #{name}", { 'action_dispatch.request.parameters' => { unreadable => name } })

      expect(event.tags).to eq(event_filter: 'failed')
      expect(event.message).to eq('')
      expect(sentry_payload).not_to include(name)
    end

    it 'logs where reading the request params failed, without the error message' do
      name = random_name
      unreadable = Object.new
      unreadable.define_singleton_method(:to_s) { raise ArgumentError, name }
      logged = []
      allow(Rails.logger).to receive(:error) { |line| logged << line }

      capture_in_request('failed', { 'action_dispatch.request.parameters' => { unreadable => 'x' } })

      expect(logged).to include(start_with("SentryEventFilter failed: ArgumentError #{__FILE__}:"))
      expect(logged.join).not_to include(name)
    end

    it 'reads the request once when installed again' do
      SentryEventFilter.install(Sentry.configuration)

      expect(Sentry::Scope.global_event_processors.size).to eq(1)
      expect(capture_in_request('no match for Smith', { 'action_dispatch.request.parameters' => { 'q' => 'Smith' } }).message).to eq('no match for [FILTERED]')
    end

    it 'filters an event of a failed delayed job, which has no request' do
      name = random_name
      job = Delayed::Job.enqueue(Delayed::PerformableMethod.new(Date, :iso8601, [name]))
      job.update!(last_error: 'last run failed for 900-11-2222')

      Delayed::Worker.new.run(job)

      event = sentry_events.find { |sent| sent.is_a?(Sentry::ErrorEvent) }
      expect(event.exception.values.first.type).to eq('Date::Error')
      expect(event.contexts[:'Delayed-Job']).to include(id: job.id.to_s, job_class: 'Date#iso8601', handler: '[FILTERED]', last_error: 'last run failed for [FILTERED]')
      expect(event.tags).not_to include(:event_filter)
      expect(sentry_payload).not_to include(name)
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

  describe 'config/initializers/sentry.rb' do
    around do |example|
      processors = Sentry::Scope.global_event_processors.dup
      example.run
    ensure
      Sentry::Scope.global_event_processors.replace(processors)
    end

    it 'filters both kinds of event and turns metrics off' do
      config = Sentry::Configuration.new
      # The SDK patches other gems when it starts, so only configure it
      allow(Sentry).to receive(:init) { |&block| block.call(config) }
      allow(ENV).to receive(:[]).and_call_original
      allow(ENV).to receive(:[]).with('WAREHOUSE_SENTRY_DSN').and_return('http://12345:67890@sentry.localdomain/sentry/42')

      load Rails.root.join('config/initializers/sentry.rb')

      expect(Sentry).to have_received(:init).once
      expect([config.before_send, config.before_send_transaction]).to all(have_attributes(receiver: an_instance_of(described_class), name: :call))
      expect(config.enable_metrics).to be(false)
      expect(Sentry::Scope.global_event_processors.size).to eq(1)
      expect(Sentry).not_to be_initialized
    end
  end
end
