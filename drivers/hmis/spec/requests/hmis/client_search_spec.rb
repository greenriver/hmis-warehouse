###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'
require_relative 'login_and_permissions'
require_relative '../../support/hmis_base_setup'
require_relative '../../support/sentry_capture'

## Request spec for the clientSearch GraphQL endpoint.
# Covers:
# - Basic tests confirming the query returns clients the user can access.
#   The model's viewable_by scope is more thoroughly tested in hmis/hud/client_access_spec.rb
# - Tests possible inputs on ClientSearchInput object: text_search, first_name, dob, etc.
#   These tests include confirmation that a ClientSearchQuery row (object recording search params so we don't put PII in the URL)
#   is created and returned in the response, for each possible query.
# - Basic tests confirming the ClientSearchQuery behavior when an existing row exists matching the input.
#   This is tested more thoroughly in models/hmis/client_search_query_spec.rb
# - In the future we should add more coverage in this file for Filters such as project and organization
#   (as distinct from the ClientSearchInput object).
RSpec.describe Hmis::GraphqlController, type: :request do
  include_context 'hmis base setup'

  let!(:ds2) { create :hmis_data_source, hmis: nil }
  let!(:p2) { create :hmis_hud_project, data_source: ds1, organization: o1, user: u1 }
  let!(:access_control) { create_access_control(hmis_user, p1) }

  before(:each) do
    hmis_login(user)
  end

  let(:query) do
    <<~GRAPHQL
      query ClientSearch(
        $input: ClientSearchInput!, $sortOrder: ClientSortOption = LAST_NAME_A_TO_Z, $filters: ClientFilterOptions
      ) {
        clientSearch(
          filters: $filters,
          limit: 100,
          offset: 0,
          sortOrder: $sortOrder,
          input: $input
        ) {
          nodes {
            id
          }
          searchQueryId
        }
      }
    GRAPHQL
  end

  # Small helpers to DRY repetitive request + extraction + matchers in facet specs
  def client_nodes_for(input)
    response, result = post_graphql(input: input) { query }
    expect(response.status).to eq(200), result.inspect
    result.dig('data', 'clientSearch', 'nodes')
  end

  def id_matcher(client)
    include('id' => client.id.to_s)
  end

  context 'User access tests where user has full access to 1 project' do
    let!(:client1) { create :hmis_hud_client, first_name: 'Darlene', last_name: 'Ranger', data_source: ds1 }
    let!(:client2) { create :hmis_hud_client, first_name: 'Darlene', last_name: 'Ranger', data_source: ds2 }
    let!(:client3) { create :hmis_hud_client, first_name: 'Darlene', last_name: 'Ranger', data_source: ds1 }

    def perform_search(input = { text_search: 'Darlene Ranger' })
      response, result = post_graphql(input: input) { query }
      expect(response.status).to eq(200), result.inspect
      result.dig('data', 'clientSearch', 'nodes')
    end

    it 'should return all unenrolled clients from HMIS data source' do
      # Even though the current user only has access to view clients at p1,
      # they can still see all "unenrolled" aka "orphaned" client records in their data source
      clients = perform_search
      expect(clients).to contain_exactly(
        include({ 'id' => client1.id.to_s }),
        include({ 'id' => client3.id.to_s }),
      )
    end

    it 'should return clients enrolled at user\'s project' do
      create(:hmis_hud_enrollment, data_source: ds1, project: p1, client: client1)
      create(:hmis_hud_enrollment, data_source: ds1, project: p2, client: client3)

      expect(client1.enrollments).to contain_exactly(satisfy { |e| !e.in_progress? })
      expect(client3.enrollments).to contain_exactly(satisfy { |e| !e.in_progress? })

      # Shouldn't see client3 since it has enrollments elsewhere
      clients = perform_search
      expect(clients).to contain_exactly(include('id' => client1.id.to_s))

      create(:hmis_hud_wip_enrollment, data_source: ds1, project: p1, client: client3)
      client3.reload

      expect(client3.enrollments).to contain_exactly(satisfy { |e| !e.in_progress? }, satisfy(&:in_progress?))

      # Now we should see client3 since it has a WIP enrollment at our project
      clients = perform_search
      expect(clients).to contain_exactly(
        include('id' => client1.id.to_s),
        include('id' => client3.id.to_s),
      )
    end

    it 'should exclude clients enrolled at other projects where user lacks can_view_clients' do
      # Grant user access to p2, but without the ability to view clients
      create_access_control(hmis_user, p2, without_permission: :can_view_clients)
      # Enroll client3 in p2
      create(:hmis_hud_enrollment, data_source: ds1, project: p2, client: client3, user: u1)

      clients = perform_search
      expect(clients).to contain_exactly(include('id' => client1.id.to_s))
    end

    it 'should return no clients if user does not have permission to view clients' do
      remove_permissions(access_control, :can_view_clients)

      clients = perform_search
      expect(clients).to be_empty
    end

    it 'should not allow search without tokens' do
      expect_gql_error post_graphql(input: {}) { query }, message: /Invalid search/
    end
  end

  describe 'Search tests' do
    let!(:client) do
      create(
        :hmis_hud_client,
        data_source: ds1,
        first_name: 'William',
        last_name: 'Smith',
        personal_id: 'db422f5fff0b8f1c9a4b81f01b00fdb4',
        ssn: '123456789',
        dob: '1999-12-01',
      )
    end

    # Create a Warehouse Destination Client with a fixed ID so we can search for it
    let!(:wh_client) do
      create(:hmis_hud_base_client, id: 5555)
      create(:hmis_warehouse_client, destination_id: 5555, data_source: client.data_source, source: client)
    end

    let!(:e1) { create(:hmis_hud_enrollment, client: client, data_source: ds1, project: p1) }
    let!(:e2_wip) { create(:hmis_hud_wip_enrollment, client: client, data_source: ds1, project: p1) }
    let!(:e3_other_hhm) { create(:hmis_hud_enrollment, data_source: ds1, project: p1, household_id: e1.household_id) }
    let!(:e4) { create(:hmis_hud_enrollment, household_id: '999', client: client, data_source: ds1, project: p1) }

    let!(:scan_code) { create(:hmis_scan_card_code, client: client, value: 'P1234') }
    let!(:deactivated_scan_code) { create(:hmis_scan_card_code, client: client, value: 'P5678', deleted_at: Time.current - 2.days) }
    let!(:expired_scan_code) { create(:hmis_scan_card_code, client: client, value: 'P6666', expires_at: Date.current - 2.days) }
    let!(:other_scan_code) { create(:hmis_scan_card_code, value: 'P9999') }
    let!(:numeric_scan_code) { create(:hmis_scan_card_code, client: client, value: '1234567') }

    it 'should search' do
      [
        # TEXT SEARCHES
        *[
          ['text: first name', 'william', true],
          ['text: last name', 'smith', true],
          ['text: last, first', 'smith, william', true],
          ['text: first last', 'william smith', true],
          ['text: partial names', 'wi sm', true],
          ['text: wrong name and not match', 'x x', false],
          ['text: personal id', 'db422f5fff0b8f1c9a4b81f01b00fdb4', true],
          ['text: wrong personal id and not match', '00000000000000000000000000000000', false],
          ['text: ssn', '123-45-6789', true],
          ['text: partial ssn', '123-45-', false], # partial ssn does not match, for PII protection, but should not raise (regression (#7576)
          ['text: wrong ssn and not match', '000-00-0000', false],
          ['text: dob', '12/01/1999', true],
          ['text: wrong dob and not match', '12/01/2000', false],
          ['text: warehouse id', '5555', true],
          ['text: scan card code', 'P1234', true],
          ['text: deactivated scan card code', 'P5678', false],
          ['text: expired scan card code', 'P6666', false],
          ['text: scan card code for another client', 'P9999', false],
          ['text: numeric scan card code', '1234567', true],
          ['text: enrollment id', "enrollment:#{e1.id}", true],
          ['text: enrollment id with extra space', " enrollment:#{e1.id} ", true],
          ['text: enrollment id with extra space after colon', "enrollment: #{e1.id} ", true],
          ['text: WIP enrollment id', "enrollment:#{e2_wip.id}", true],
          ['text: enrollment id without correct prefix', e1.id, false],
          ['text: wrong enrollment id', 'enrollment:123', false],
          ['text: wrong enrollment id (other hhm\'s id)', "enrollment:#{e3_other_hhm.id}", false],
          ['text: non-numeric enrollment id', 'enrollment:123ABC', false],
          ['text: household id', "household:#{e1.household_id}", true],
          ['text: household id with extra dashes', "household:#{e1.household_id.insert(-9, '-')}", true],
          ['text: household id with extra space', " household:#{e1.household_id} ", true],
          ['text: household id with extra space after colon', "household: #{e1.household_id} ", true],
          ['text: numeric household id', 'household:999', true],
          ['text: WIP household id', "household:#{e2_wip.household_id}", true],
          ['text: household id without correct prefix', e1.household_id, false],
          ['text: wrong household id', 'householdid:notreal', false],
        ].map { |desc, text, match| [desc, { text_search: text.to_s }, match] },
        # OTHER FILTERS
        ['personal id', { personal_id: client.personal_id }, true],
        ['wrong personal id and not match', { personal_id: '00000000000000000000000000000000' }, false],
        ['first name', { first_name: 'William' }, true],
        # TODO: Test nickname match
        # TODO: Test metaphone match
        ['wrong first name and not match', { first_name: 'Dave' }, false],
        ['last name', { last_name: 'Smith' }, true],
        # TODO: Test nickname match
        # TODO: Test metaphone match
        ['wrong last name and not match', { last_name: 'Jones' }, false],
        ['last 4 of ssn', { ssn_serial: '6789' }, true],
        ['wrong last 4 of ssn and not match', { ssn_serial: '0000' }, false],
        ['dob d/m/yyyy', { dob: '1/12/1999' }, true],
        ['dob yyyy-mm-dd', { dob: '1999-12-01' }, true],
        ['wrong dob and not match', { dob: '2000-12-01' }, false],
        # TODO: Projects filter
        # TODO: Organizations filter
      ].each do |desc, input, match|
        response, result = post_graphql(input: input) { query }

        aggregate_failures "checking #{desc}" do
          expect(response.status).to eq(200), "Failed: '#{desc}' #{result.inspect}"

          # Confirm client search results
          clients = result.dig('data', 'clientSearch', 'nodes')
          matcher = include({ 'id' => client.id.to_s })
          if match
            expect(clients).to matcher, "Failed: '#{desc}'"
          else
            expect(clients).not_to matcher, "Failed: '#{desc}'"
          end

          # Confirm ClientSearchQuery row was created
          query_id = result.dig('data', 'clientSearch', 'searchQueryId')
          expect(query_id).not_to be_nil
          search_query = Hmis::ClientSearchQuery.find(query_id)
          expect(search_query.params).to eq(input.deep_stringify_keys.transform_values(&:strip))
          expect(search_query.created_by).to eq(hmis_user)
          expect(search_query.data_source_id).to eq(ds1.id)
        end
      end
    end
  end

  describe 'custom client names search tests' do
    let!(:client) do
      create(
        :hmis_hud_client,
        data_source: ds1,
        FirstName: 'db422f5fff0b8f1c9a4b81f01b00fdb4',
        LastName: 'db422f5fff0b8f1c9a4b81f01b00fdb4',
        PersonalID: 'db422f5fff0b8f1c9a4b81f01b00fdb4',
        SSN: '123456789',
        DOB: '1999-12-01',
      )
    end

    before(:each) do
      client.names.create!(
        first: 'William',
        last: 'Smith',
        user_id: client.user_id,
        data_source_id: client.data_source_id,
      )
    end

    [
      *[
        ['text: first name', 'william', true],
        ['text: last name', 'smith', true],
        ['text: last, first', 'smith, william', true],
        ['text: first last', 'william smith', true],
        ['text: partial names', 'wi sm', true],
      ].map { |desc, text, match| [desc, { text_search: text }, match] },
      ['first name', { first_name: 'William' }, true],
      ['last name', { last_name: 'Smith' }, true],
    ].each do |desc, input, match|
      it "should search custom client names by #{desc}" do
        response, result = post_graphql(input: input) { query }

        sleep(0.01) # sleep for some funky test failures(?)
        aggregate_failures 'checking response' do
          expect(response.status).to eq(200), result.inspect
          clients = result.dig('data', 'clientSearch', 'nodes')
          matcher = include({ 'id' => client.id.to_s })
          match ? expect(clients).to(matcher) : expect(clients).not_to(matcher)
        end
      end
    end
  end

  describe 'Facet-only filtering coverage' do
    context 'last_name only' do
      let!(:smith1) { create :hmis_hud_client, data_source: ds1, first_name: 'Alice', last_name: 'Smith' }
      let!(:smith2) { create :hmis_hud_client, data_source: ds1, first_name: 'Bob', last_name: 'Smith' }
      let!(:jones)  { create :hmis_hud_client, data_source: ds1, first_name: 'Carol', last_name: 'Jones' }

      it 'returns only clients whose last name starts with the prefix' do
        clients = client_nodes_for({ last_name: 'Smith' })
        expect(clients).to include(id_matcher(smith1))
        expect(clients).to include(id_matcher(smith2))
        expect(clients).not_to include(id_matcher(jones))
      end
    end

    context 'first_name only' do
      let!(:will) { create :hmis_hud_client, data_source: ds1, first_name: 'Will', last_name: 'Adams' }
      let!(:willa) { create :hmis_hud_client, data_source: ds1, first_name: 'Willa', last_name: 'Brown' }
      let!(:xavier) { create :hmis_hud_client, data_source: ds1, first_name: 'Xavier', last_name: 'Clark' }

      it 'returns only clients whose first name starts with the prefix' do
        clients = client_nodes_for({ first_name: 'Will' })
        expect(clients).to include(id_matcher(will))
        expect(clients).to include(id_matcher(willa))
        expect(clients).not_to include(id_matcher(xavier))
      end
    end

    context 'ssn_serial only' do
      let!(:match) { create :hmis_hud_client, data_source: ds1, ssn: '111223333' }
      let!(:non_match) { create :hmis_hud_client, data_source: ds1, ssn: '444556666' }

      it 'returns only clients whose SSN ends with the last 4' do
        clients = client_nodes_for({ ssn_serial: '3333' })
        expect(clients).to include(id_matcher(match))
        expect(clients).not_to include(id_matcher(non_match))
      end
    end

    context 'dob only' do
      let!(:match) { create :hmis_hud_client, data_source: ds1, dob: '2001-05-23' }
      let!(:non_match) { create :hmis_hud_client, data_source: ds1, dob: '1990-01-01' }

      it 'returns only clients whose DOB matches' do
        clients = client_nodes_for({ dob: '2001-05-23' })
        expect(clients).to include(id_matcher(match))
        expect(clients).not_to include(id_matcher(non_match))
      end
    end

    context 'organizations filter' do
      let!(:org_a) { o1 }
      let!(:org_b) { create :hmis_hud_organization, data_source: ds1 }
      let!(:proj_a) { p1 }
      let!(:proj_b) { create :hmis_hud_project, data_source: ds1, organization: org_b, user: u1 }

      let!(:in_org_a) { create :hmis_hud_client, data_source: ds1, first_name: 'Nora', last_name: 'Able' }
      let!(:in_org_b) { create :hmis_hud_client, data_source: ds1, first_name: 'Nolan', last_name: 'Baker' }
      let!(:unenrolled) { create :hmis_hud_client, data_source: ds1, first_name: 'Nina', last_name: 'Carson' }

      before do
        create(:hmis_hud_enrollment, data_source: ds1, project: proj_a, client: in_org_a)
        create(:hmis_hud_enrollment, data_source: ds1, project: proj_b, client: in_org_b)
      end

      it 'filters clients by organization via project enrollment' do
        # add a neutral first_name to satisfy the "at least 1 search param" rule
        response, result = post_graphql(input: { first_name: 'N' }, filters: { organization: [org_a.id] }) { query }
        expect(response.status).to eq(200), result.inspect
        clients = result.dig('data', 'clientSearch', 'nodes')
        expect(clients).to include(id_matcher(in_org_a))
        expect(clients).not_to include(id_matcher(in_org_b))
        # unenrolled should not be included by organization filter
        expect(clients).not_to include(id_matcher(unenrolled))
      end
    end
  end
  describe 'Searching against bad data' do
    let!(:client) { create :hmis_hud_client, first_name: 'Genevieve', data_source: ds1 }
    def perform_search
      post_graphql(input: { first_name: client.first_name }) { query }
    end

    it 'should raise when authorization check failed (regression #6641)' do
      # remove client access
      remove_permissions(access_control, :can_view_clients)

      # mock a scenario where client search incorrectly returns a Client that will fail the `authorized?` check (ClientAccessLoader query)
      expect(Hmis::Hud::Client).to receive(:client_search).and_return(Hmis::Hud::Client.where(id: client.id))

      expect_gql_error perform_search, message: /failed authorization check/
    end

    context 'when there are multiple hmis installations' do
      # Create a 2nd data source and give hmis_user permission to view clients in it
      let!(:ds2) { create :hmis_data_source }
      # Create a client in the 2nd data source
      let!(:client2) { create :hmis_hud_client, data_source: ds2 }

      it 'should raise when querying client in a different data source (regression #6758)' do
        # Remove client access from ds1
        remove_permissions(access_control, :can_view_clients)
        # Add permissions in ds2. The query below will still fail because it is querying in the ds1 context.
        create_access_control(hmis_user, ds2, with_permission: [:can_view_clients])

        # Mock a scenario where client search incorrectly returns a client in ds2.
        # (This wouldn't happen in real life thanks to viewable_by scope)
        expect(Hmis::Hud::Client).to receive(:client_search).and_return(Hmis::Hud::Client.where(id: client2.id))

        # Object-level authorization (i.e. HmisSchema::Client.authorized?) should still cause the query to fail
        expect_gql_error perform_search, message: /failed authorization check/
      end
    end

    context 'when client has an Enrollment at a deleted project (regression #6641)' do
      before(:each) do
        # client has 1 non-deleted Enrollment that is at a deleted Project (specific regression scenario)
        enrollment = create(:hmis_hud_enrollment, client: client, data_source: ds1)
        enrollment.project.delete
        raise unless enrollment.reload.project.nil? # confirm setup
      end

      it 'should return the client' do
        # search should successfully return the client, despite their "bad" Enrollment
        response, result = perform_search
        expect(response.status).to eq(200), result.inspect
        clients = result.dig('data', 'clientSearch', 'nodes')
        expect(clients).to contain_exactly(a_hash_including({ 'id' => client.id.to_s }))
      end
    end
  end

  describe 'search by configured external ID' do
    let!(:id_type) { create(:external_id_type, data_source: ds1, namespace: 'legacy_a') }

    let(:omni_query) do
      <<~GRAPHQL
        query ClientOmniSearch($textSearch: String!) {
          clientOmniSearch(textSearch: $textSearch) {
            nodes {
              id
            }
          }
        }
      GRAPHQL
    end

    def client_holding(value, project:, last_name: 'Zzholder')
      client = create(:hmis_hud_client, data_source: ds1, first_name: 'Quentin', last_name: last_name, with_enrollment_at: project)
      create(:legacy_external_id, source: client, value: value) if value
      client
    end

    describe 'error reports' do
      include_context 'sentry capture'

      # Lower case, so a match doesn't depend on how a query cases the term
      let(:first_name) { "qa#{SecureRandom.alphanumeric(10).downcase}" }
      let(:last_name) { "zz#{SecureRandom.alphanumeric(10).downcase}" }
      let!(:named_client) { create(:hmis_hud_client, data_source: ds1, first_name: first_name, last_name: last_name, with_enrollment_at: p1) }

      # Leave only what the request itself records
      def clear_setup_breadcrumbs
        Sentry.get_current_scope.clear_breadcrumbs
      end

      def expect_one_report_without(*terms, error:)
        expect(sentry_events.size).to eq(1)
        expect(sentry_payload).to include(error)
        terms.each { |term| expect(sentry_payload.downcase).not_to include(term) }
      end

      context 'when the ID type lookup fails' do
        before do
          allow(HmisExternalApis::ExternalIdType).to receive(:pluck).and_raise(ActiveRecord::StatementInvalid, 'ID type lookup failed')
        end

        it 'reports a failed text search without the search term' do
          clear_setup_breadcrumbs

          response, result = post_graphql(input: { text_search: last_name }) { query }

          expect(response.status).to eq(500), result.inspect
          expect(result['errors'].first['message']).to eq('ID type lookup failed')
          expect_one_report_without(last_name, error: 'ID type lookup failed')
        end

        it 'reports a failed request once, with the message on the exception only' do
          clear_setup_breadcrumbs

          post_graphql(input: { text_search: last_name }) { query }

          event = sentry_events.sole
          expect(event.exception.values.first.value).to include('ID type lookup failed')
          expect(event.contexts['errorInfo']).to include(message: 'GraphQL request failed', backtrace: include('client_extension.rb'))
          expect(event.contexts['errorInfo'].to_s).not_to include('ID type lookup failed')
        end
      end

      it 'reports the type of variables that are not a Hash, without their content' do
        clear_setup_breadcrumbs

        post '/hmis/hmis-gql', params: { query: query, variables: [last_name] }.to_json, headers: graphql_post_headers

        expect(response.status).to eq(500)
        expect(sentry_events.sole.exception.values.first.value).to start_with('Unexpected variables type: Array')
        expect(sentry_payload.downcase).not_to include(last_name)
      end

      context 'when a resolver reports an error during a field search' do
        before do
          allow_any_instance_of(Types::HmisSchema::Client).to receive(:external_ids) do
            # Raised, so the report has a stack trace
            begin
              raise 'resolver reported an error'
            rescue RuntimeError => e
              Sentry.capture_exception(e)
            end
            []
          end
        end

        it 'reports it without the search terms' do
          clear_setup_breadcrumbs

          response, result = post_graphql(input: { first_name: first_name, last_name: last_name }) do
            <<~GRAPHQL
              query ClientSearch($input: ClientSearchInput!) {
                clientSearch(input: $input) {
                  nodes {
                    id
                    externalIds { identifier }
                  }
                }
              }
            GRAPHQL
          end

          expect(response.status).to eq(200), result.inspect
          expect(result.dig('data', 'clientSearch', 'nodes').map { |node| node['id'] }).to eq([named_client.id.to_s])
          expect_one_report_without(first_name, last_name, error: 'resolver reported an error')
          expect(sentry_events.sole.exception.values.first.stacktrace&.frames).to be_present
        end

        # The search box takes the last four digits, but accepts more
        [4, 9].each do |digits|
          it "reports a field search by name, #{digits} SSN digits and birth date without those values" do
            # The zero keeps the last four from matching a line number or record ID in the report
            ssn = "9#{SecureRandom.random_number(1_000..9_999)}0#{SecureRandom.random_number(100..999)}"
            dob = Date.new(1950, 1, 1) + SecureRandom.random_number(10_000)
            named_client.update!(SSN: ssn, DOB: dob)
            clear_setup_breadcrumbs

            input = { first_name: first_name, last_name: last_name, ssn_serial: ssn.last(digits), dob: dob.iso8601 }
            query_with_ids = <<~GRAPHQL
              query ClientSearch($input: ClientSearchInput!) {
                clientSearch(input: $input) {
                  nodes {
                    id
                    externalIds { identifier }
                  }
                }
              }
            GRAPHQL
            _, result = post_graphql_single(query: query_with_ids, variables: { input: input }, headers: { 'X-Hmis-Client-Id' => named_client.id.to_s })

            expect(result.dig('data', 'clientSearch', 'nodes').map { |node| node['id'] }).to eq([named_client.id.to_s])
            expect_one_report_without(first_name, last_name, dob.iso8601, dob.strftime('%m/%d/%Y'), ssn, error: 'resolver reported an error')
            expect(sentry_events.sole.exception.values.first.stacktrace&.frames).to be_present
            expect(sentry_payload).not_to match(/(?<![\h.])#{ssn.last(4)}(?!\h)/)

            expect(sentry_events.sole.request.headers['X-Hmis-Client-Id']).to eq(named_client.id.to_s)
            crumbs = sentry_events.sole.breadcrumbs.members
            params = crumbs.find { |crumb| crumb.category == 'start_processing.action_controller' }.data
            expect(params[:controller]).to eq('Hmis::GraphqlController')
            expect(params[:params].dig('variables', 'input')).to eq(
              'firstName' => '[FILTERED]', 'lastName' => '[FILTERED]', 'ssnSerial' => '[FILTERED]', 'dob' => '[FILTERED]',
            )
            sql = crumbs.filter_map { |crumb| crumb.data[:sql] }
            expect(sql).to include(match(/"Client"\."SSN".*"Client"\."DOB"|"Client"\."DOB".*"Client"\."SSN"/m))
            expect(sql).to include(match(/INTO "hmis_client_search_queries".* VALUES \(\?, \?, #{hmis_user.id}, #{ds1.id},/m))
          end
        end
      end
    end

    {
      'clientSearch' => ->(spec, term) { spec.post_graphql(input: { text_search: term }) { spec.query } },
      'clientOmniSearch' => ->(spec, term) { spec.post_graphql(text_search: term) { spec.omni_query } },
    }.each do |field, request|
      context "with #{field}" do
        define_method(:found_ids) do |term|
          response, result = request.call(self, term)
          expect(response.status).to eq(200), result.inspect
          result.dig('data', field, 'nodes').map { |node| node['id'].to_i }
        end

        it 'returns a client only to a user who can view them' do
          client = client_holding('48481', project: p2)

          expect(found_ids('48481')).to eq([])

          create_access_control(hmis_user, p2)
          expect(found_ids('48481')).to eq([client.id])
        end

        it 'returns a visible name match and omits a hidden client holding the name as an ID' do
          visible = client_holding(nil, project: p1, last_name: 'Smith')
          client_holding('SMITH', project: p2)

          expect(found_ids('smith')).to eq([visible.id])
        end

        it 'finds a two-letter ID only for a client the user can view' do
          visible = client_holding('QY', project: p1)
          hidden = client_holding('QZ', project: p2)

          expect(found_ids('qy')).to eq([visible.id])
          expect(found_ids('qz')).to eq([])

          create_access_control(hmis_user, p2)
          expect(found_ids('qz')).to eq([hidden.id])
        end

        it "omits a restricted client holding a visible client's scan card code as an ID" do
          visible = client_holding(nil, project: p1, last_name: 'Zzcard')
          create(:hmis_scan_card_code, client: visible, value: 'AB123')
          restricted = client_holding('AB123', project: p1)
          restricted.mark_as_restricted!(user: hmis_user)

          expect(found_ids('AB123')).to contain_exactly(visible.id, restricted.id)

          remove_permissions(access_control, :can_view_restricted_clients)
          expect(found_ids('AB123')).to eq([visible.id])
        end

        context 'for a restricted client' do
          let!(:restricted) { client_holding('SMITH', project: p1).tap { |c| c.mark_as_restricted!(user: hmis_user) } }
          before { create(:legacy_external_id, source: restricted, value: '48481') }

          it 'returns the client to a user who can view restricted clients' do
            expect(found_ids('smith')).to eq([restricted.id])
            expect(found_ids('48481')).to eq([restricted.id])
          end

          it 'omits the client, and keeps the name match, for a user who cannot view restricted clients' do
            visible = client_holding(nil, project: p1, last_name: 'Smith')
            remove_permissions(access_control, :can_view_restricted_clients)

            expect(found_ids('smith')).to eq([visible.id])
            expect(found_ids('48481')).to eq([])
          end
        end
      end
    end
  end

  describe 'error report of a request that fails after its search has run' do
    include_context 'sentry capture'

    let(:first_name) { "qa#{SecureRandom.alphanumeric(10).downcase}" }
    let(:last_name) { "zz#{SecureRandom.alphanumeric(10).downcase}" }
    let!(:named_client) { create(:hmis_hud_client, data_source: ds1, first_name: first_name, last_name: last_name, with_enrollment_at: p1) }

    # The activity log is written once the query has a result
    def report_of_search(input, message: 'failed')
      allow(Hmis::ActivityLog).to receive(:insert_all!).and_raise(ActiveRecord::StatementInvalid, message)
      clear_sentry_events
      response, result = post_graphql(input: input) { query }
      expect(response.status).to eq(500), result.inspect
      sentry_events.sole
    end

    def recorded_sql(event)
      event.breadcrumbs.members.filter_map { |crumb| crumb.data[:sql] }
    end

    it 'removes names and the last four SSN digits from the exception message and keeps the client ID' do
      last_four = "0#{SecureRandom.random_number(100..999)}"

      event = report_of_search(
        { first_name: first_name, last_name: last_name, ssn_serial: last_four },
        message: "no match for #{first_name}, #{last_name.upcase} or #{last_four} in client #{named_client.id}",
      )

      expect(event.exception.values.first.value).to start_with("no match for [FILTERED], [FILTERED] or [FILTERED] in client #{named_client.id} (")
      expect(sentry_payload.downcase).not_to include(first_name)
      expect(sentry_payload.downcase).not_to include(last_name)
    end

    it 'leaves an SSN and a birth date sent as search text out of the report' do
      ssn = "9#{SecureRandom.random_number(10_000_000..99_999_999)}"
      dashed_ssn = [ssn[0, 3], ssn[3, 2], ssn[5, 4]].join('-')
      dob = Date.new(1950, 1, 1) + SecureRandom.random_number(10_000)

      { 'SSN' => dashed_ssn, 'DOB' => dob.strftime('%m/%d/%Y') }.each do |column, term|
        event = report_of_search({ text_search: term }, message: "no match for #{term}")

        expect(event.exception.values.first.value).to start_with('no match for [FILTERED] (')
        params = event.breadcrumbs.members.find { |crumb| crumb.category == 'start_processing.action_controller' }.data[:params]
        expect(params.dig('variables', 'input')).to eq('textSearch' => '[FILTERED]')
        expect(recorded_sql(event)).to include(match(/"Client"\."#{column}" = \?/))
        [ssn, dashed_ssn, dob.iso8601, dob.strftime('%m/%d/%Y')].each { |value| expect(sentry_payload).not_to include(value) }
      end
    end

    it 'leaves an SSN with a leading zero out of the report and keeps a client ID' do
      digits = SecureRandom.random_number(10_000_000..99_999_999).to_s

      event = report_of_search({ text_search: "0#{digits}" })
      expect(recorded_sql(event)).to include(match(/"Client"\."PersonalID" = \?/))
      expect(sentry_payload).not_to include(digits)

      event = report_of_search({ text_search: named_client.id.to_s })
      expect(recorded_sql(event)).to include(match(/"Client"\."id" = #{named_client.id}\b/))
    end
  end

  # Search query tracking is tested for each input type above in the 'should search' examples.
  # Here, just test the behavior when there is an existing search query.
  describe 'searching with existing search query' do
    let!(:client1) { create :hmis_hud_client, first_name: 'Darlene', last_name: 'Ranger', data_source: ds1 }

    context 'when there is an existing search query' do
      let!(:search_query) { create :hmis_client_search_query, created_by: hmis_user, params: { 'text_search' => 'Range' } }

      it 'reuses the existing search query when searching for the same params' do
        response, result = post_graphql(input: { text_search: 'Range' }) { query }
        expect(response.status).to eq(200), result.inspect
        expect(result.dig('data', 'clientSearch', 'searchQueryId')).to eq(search_query.id)
        results = result.dig('data', 'clientSearch', 'nodes')
        expect(results).to contain_exactly(a_hash_including({ 'id' => client1.id.to_s }))
      end
    end

    context 'when there is an existing search query created by a different user' do
      let!(:other_user) { create :hmis_user, data_source: ds1 }
      let!(:existing_query) { create :hmis_client_search_query, created_by: other_user, params: { 'text_search' => 'Range' } }

      it 'creates a new search query when searching for the same params' do
        expect do
          response, result = post_graphql(input: { text_search: 'Range' }) { query }
          expect(response.status).to eq(200), result.inspect
          expect(result.dig('data', 'clientSearch', 'searchQueryId')).not_to eq(existing_query.id)
        end.to change(Hmis::ClientSearchQuery, :count).by(1)
      end
    end
  end
end

RSpec.configure do |c|
  c.include GraphqlHelpers
end
