###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'
require 'shared_contexts/enrollment_rollup_context'
require 'shared_contexts/hud_enrollment_builders'
include ActiveJob::TestHelper

RSpec.describe GrdaWarehouse::Hud::Client, type: :model do
  let(:client) { build :grda_warehouse_hud_client }

  it 'has HispanicLatina* aliases' do
    # HispanicLatinaeo exists in the warehouse Client table
    expect(described_class.attribute_names).to include('HispanicLatinaeo')

    # CamelCase alias
    client.HispanicLatinaeo = 1
    expect(client.HispanicLatinao).to eq(1)
    client.HispanicLatinao = 2
    expect(client.HispanicLatinaeo).to eq(2)

    # snake_case aliases
    expect(client.hispanic_latinao).to eq(2)
    expect(client.hispanic_latinaeo).to eq(2)
    client.hispanic_latinao = 0
    expect(client.HispanicLatinaeo).to eq(0)
    expect(client.HispanicLatinao).to eq(0)
  end

  let(:client_signed_yesterday) { build :grda_warehouse_hud_client, housing_release_status: client.class.full_release_string, consent_form_signed_on: Date.yesterday }
  let(:client_signed_2_years_ago) { build :grda_warehouse_hud_client, housing_release_status: client.class.full_release_string, consent_form_signed_on: 2.years.ago.to_date }
  let(:client_signed_2_years_ago_short_consent) { build :grda_warehouse_hud_client, housing_release_status: client.class.full_release_string, consent_form_signed_on: 2.years.ago.to_date }
  let(:client_signed_3_years_ago_short_consent) { build :grda_warehouse_hud_client, housing_release_status: client.class.full_release_string, consent_form_signed_on: 3.years.ago.to_date }

  context 'when created' do
    before(:each) do
      client
    end
    context 'and send_notifications true' do
      it 'queues a notify job' do
        expect do
          client.send_notifications = true
          client.save
        end.to have_enqueued_job.on_queue('mailers')
      end
    end
    context 'and send_notifications false' do
      it 'does not queue a notify job' do
        expect do
          client.send_notifications = false
          client.save
        end.to change(ActiveJob::Base.queue_adapter.enqueued_jobs, :size).by 0
      end
    end
  end

  describe 'with paper trail enabled' do
    # call the factory outside of expect block to isolate version side effects
    let!(:client) { create :grda_warehouse_hud_client }

    around(:example) { |ex| PaperTrailHelper.with_paper_trail { ex.run } }

    it 'tracks versions for committed changes to the correct table' do
      expect do
        client.update!(last_name: "test-#{Time.current.to_f}")
      end.to change(client.versions, :count).by(1).
        and change(GrdaWarehouse::Version, :count).by(1).
        and not_change(PaperTrail::Version, :count)
    end

    it 'rolls back versions within a transaction' do
      expect do
        client.transaction do
          client.update!(last_name: "test-#{Time.current.to_f}")
          raise ActiveRecord::Rollback
        end
      end.to not_change(client.versions, :count)
    end
  end

  describe 'searching' do
    let!(:client_no_whitespace) { create :authoritative_hud_client, first_name: 'HasNo', last_name: 'Whitespace', ssn: '123456789', dob: '2000-01-01'.to_date }
    let!(:client_trailing_whitespace) { create :authoritative_hud_client, first_name: 'Trailing ', last_name: 'Whitespace ', ssn: '234567891', dob: '2000-01-02'.to_date }
    let!(:client_leading_whitespace) { create :authoritative_hud_client, first_name: ' Leading', last_name: ' Whitespace', ssn: '345678912', dob: '2000-01-03'.to_date }

    let!(:warehouse_client_no_whitespace) { create :warehouse_client, source: client_no_whitespace, destination: client_no_whitespace }
    let!(:warehouse_client_trailing_whitespace) { create :warehouse_client, source: client_trailing_whitespace, destination: client_trailing_whitespace }
    let!(:warehouse_client_leading_whitespace) { create :warehouse_client, source: client_leading_whitespace, destination: client_leading_whitespace }

    describe 'text_search' do
      def whitespace_text_search_expects(search_string, expected_clients)
        expect(GrdaWarehouse::Hud::Client.text_search(search_string).to_a).to include(*expected_clients)
        expect(GrdaWarehouse::Hud::Client.text_search("#{search_string} ").to_a).to include(*expected_clients)
        expect(GrdaWarehouse::Hud::Client.text_search(" #{search_string} ").to_a).to include(*expected_clients)
        expect(GrdaWarehouse::Hud::Client.text_search(" #{search_string} ").to_a).to include(*expected_clients)
        expect(GrdaWarehouse::Hud::Client.text_search(search_string.gsub(' ', '   ')).to_a).to include(*expected_clients)
      end

      it 'searching last name returns clients regardless of included leading/trailing whitespace' do
        whitespace_text_search_expects('Whitespace', [
                                         client_no_whitespace,
                                         client_trailing_whitespace,
                                         client_leading_whitespace,
                                       ])
      end

      it 'searching first name returns clients regardless of included leading/trailing whitespace' do
        whitespace_text_search_expects('HasNo', client_no_whitespace)
        whitespace_text_search_expects('Trailing', client_trailing_whitespace)
        whitespace_text_search_expects('Leading', client_leading_whitespace)
      end

      it 'searching full name returns clients regardless of included leading/trailing whitespace' do
        whitespace_text_search_expects('HasNo Whitespace', client_no_whitespace)
        whitespace_text_search_expects('Trailing Whitespace', client_trailing_whitespace)
        whitespace_text_search_expects('Leading Whitespace', client_leading_whitespace)
      end

      it 'returns a relation whose select can be narrowed to a single column for use as a subquery' do
        # Cohorts::ClientsController#calculate_search_result_data chains .select(:id) onto the
        # text_search result to use it as an `id IN (subquery)` filter elsewhere. Since
        # ActiveRecord's #select accumulates rather than replaces select_values, a stray extra
        # select column on the text_search relation (e.g. the match score) would make that
        # subquery select more than one column and raise PG::SyntaxError.
        subquery = GrdaWarehouse::Hud::Client.text_search('Whitespace').reorder(id: :asc).select(:id)
        matches = GrdaWarehouse::Hud::Client.where(id: subquery)

        expect(matches.to_a).to contain_exactly(
          client_no_whitespace,
          client_trailing_whitespace,
          client_leading_whitespace,
        )
      end
    end

    describe 'strict_search' do
      def whitespace_strict_search_expects(client)
        scope = GrdaWarehouse::Hud::Client
        # Setup search criteria.
        # Remove leading/trailing whitespaces to normalize the names before running through the tests
        # We are not including dob as matching 3 will get a result, so don't want to match more than 3 criteria for these tests
        criteria = {
          first_name: client.first_name.strip,
          last_name: client.last_name.strip,
          ssn: client.ssn,
          dob: nil,
        }
        search_criteria = criteria.dup
        expect(GrdaWarehouse::Hud::Client.strict_search(search_criteria, client_scope: scope).to_a).to include(client)
        search_criteria[:first_name] = "#{criteria[:first_name]} "
        search_criteria[:last_name] = "#{criteria[:last_name]} "
        expect(GrdaWarehouse::Hud::Client.strict_search(search_criteria, client_scope: scope).to_a).to include(client)
        search_criteria[:first_name] = " #{criteria[:first_name]}"
        search_criteria[:last_name] = " #{criteria[:last_name]}"
        expect(GrdaWarehouse::Hud::Client.strict_search(search_criteria, client_scope: scope).to_a).to include(client)
        search_criteria[:first_name] = " #{criteria[:first_name]} "
        search_criteria[:last_name] = " #{criteria[:last_name]} "
        expect(GrdaWarehouse::Hud::Client.strict_search(search_criteria, client_scope: scope).to_a).to include(client)
        search_criteria[:first_name] = criteria[:first_name].gsub(' ', '   ')
        search_criteria[:last_name] = criteria[:last_name].gsub(' ', '   ')
        expect(GrdaWarehouse::Hud::Client.strict_search(search_criteria, client_scope: scope).to_a).to include(client)
      end

      it 'searching returns client regardless of leading/trailing whitespace in first/last name' do
        whitespace_strict_search_expects(client_no_whitespace)
        whitespace_strict_search_expects(client_trailing_whitespace)
        whitespace_strict_search_expects(client_leading_whitespace)
      end
    end

    describe 'text_search with HMIS restriction' do
      let!(:hmis_ds) { create(:hmis_primary_data_source) }
      let!(:hmis_user) { create(:hmis_user, data_source: hmis_ds) }
      # A hex PersonalID, as the HMIS assigns. The hmis_hud_client and warehouse client factories keep
      # separate PersonalID sequences that both start at 100, so a sequence value can collide with the
      # PersonalID of a client from the outer 'searching' setup, depending on which specs ran first.
      let!(:restricted_source_client) { create(:hmis_hud_client, data_source: hmis_ds, PersonalID: SecureRandom.hex(16), first_name: 'Zzrestrict', last_name: 'Zzclient', ssn: '999887777', dob: Date.new(1980, 5, 5)) }
      let!(:restricted_destination_client) { create(:grda_warehouse_hud_client) }
      let!(:unrestricted_source_client) { create(:hmis_hud_client, data_source: hmis_ds, first_name: 'Zzopen', last_name: 'Zzclient', ssn: '111223333', dob: Date.new(1981, 6, 6)) }
      let!(:unrestricted_destination_client) { create(:grda_warehouse_hud_client) }

      before do
        GrdaWarehouse::WarehouseClient.create!(destination_id: restricted_destination_client.id, source_id: restricted_source_client.id, data_source_id: hmis_ds.id, id_in_source: restricted_source_client.id.to_s)
        GrdaWarehouse::WarehouseClient.create!(destination_id: unrestricted_destination_client.id, source_id: unrestricted_source_client.id, data_source_id: hmis_ds.id, id_in_source: unrestricted_source_client.id.to_s)
        restricted_source_client.mark_as_restricted!(user: hmis_user)
      end

      it 'does not find a restricted client by SSN' do
        expect(GrdaWarehouse::Hud::Client.text_search('999-88-7777').to_a).to eq([])
      end

      it 'still finds an unrestricted client by SSN' do
        expect(GrdaWarehouse::Hud::Client.text_search('111-22-3333').to_a).to eq([unrestricted_destination_client])
      end

      it 'does not find a restricted client by name' do
        expect(GrdaWarehouse::Hud::Client.text_search('Zzrestrict Zzclient').to_a).to eq([])
      end

      it 'still finds a restricted client by DOB' do
        expect(GrdaWarehouse::Hud::Client.text_search('05/05/1980').to_a).to eq([restricted_destination_client])
      end

      it 'still finds a restricted client by exact PersonalID' do
        expect(GrdaWarehouse::Hud::Client.text_search(restricted_source_client.PersonalID).to_a).to eq([restricted_destination_client])
      end

      context 'when the user can view restricted clients' do
        let(:user) { create(:acl_user) }
        let!(:p1) { create(:hud_project, data_source: hmis_ds) }
        let!(:p2) { create(:hud_project, data_source: hmis_ds) }
        let(:viewer_role) { create(:role, can_view_clients: true, can_search_own_clients: true, can_view_restricted_clients: true) }
        let(:plain_role) { create(:role, can_view_clients: true, can_search_own_clients: true) }

        before do
          create(:hud_enrollment, data_source_id: hmis_ds.id, PersonalID: restricted_source_client.PersonalID, ProjectID: p1.ProjectID)
        end

        it 'finds the restricted client by name when the permission is at its project' do
          grant_project_access(user, viewer_role, [p1], mode: :acl)
          expect(GrdaWarehouse::Hud::Client.text_search('Zzrestrict Zzclient', user: user).to_a).to eq([restricted_destination_client])
        end

        it 'does not find it by SSN when the permission is only at another project' do
          grant_project_access(user, plain_role, [p1], mode: :acl)
          grant_project_access(user, viewer_role, [p2], mode: :acl)
          expect(GrdaWarehouse::Hud::Client.text_search('999-88-7777', user: user).to_a).to eq([])
        end

        it 'finds it through viewer without a searchable_to filter' do
          grant_project_access(user, viewer_role, [p1], mode: :acl)
          expect(GrdaWarehouse::Hud::Client.text_search('Zzrestrict Zzclient', viewer: user).to_a).to eq([restricted_destination_client])
        end

        it 'still excludes it when called with no viewer' do
          grant_project_access(user, viewer_role, [p1], mode: :acl)
          expect(GrdaWarehouse::Hud::Client.text_search('Zzrestrict Zzclient').to_a).to eq([])
        end

        describe 'strict_search' do
          let(:criteria) { { first_name: 'Zzrestrict', last_name: 'Zzclient', ssn: '999887777', dob: nil } }

          before { grant_project_access(user, viewer_role, [p1], mode: :acl) }

          it 'finds the restricted client for a viewer with the permission at its project' do
            expect(GrdaWarehouse::Hud::Client.strict_search(criteria, client_scope: GrdaWarehouse::Hud::Client, viewer: user).to_a).to eq([restricted_destination_client])
          end

          it 'excludes it with no viewer' do
            expect(GrdaWarehouse::Hud::Client.strict_search(criteria, client_scope: GrdaWarehouse::Hud::Client).to_a).to eq([])
          end
        end

        describe '#potential_matches' do
          # A second identity whose source shares the restricted client's name; DOB nil skips the age filter.
          let!(:searcher) { create(:grda_warehouse_hud_client) }
          let!(:searcher_source) { create(:hmis_hud_client, data_source: hmis_ds, first_name: 'Zzrestrict', last_name: 'Zzclient', dob: nil) }

          before do
            GrdaWarehouse::WarehouseClient.create!(destination_id: searcher.id, source_id: searcher_source.id, data_source_id: hmis_ds.id, id_in_source: searcher_source.id.to_s)
            grant_project_access(user, viewer_role, [p1], mode: :acl)
          end

          it 'lists the restricted client for a viewer with the permission at its project' do
            expect(searcher.potential_matches(viewer: user)[:by_name].to_a).to eq([restricted_destination_client])
          end

          it 'omits it with no viewer' do
            expect(searcher.potential_matches).to eq({})
          end
        end
      end
    end

    describe 'retention-inactive clients' do
      let!(:warehouse_ds) { create(:destination_data_source) }
      let!(:source_ds) { create(:source_data_source) }
      let!(:inactive_source) { create(:grda_warehouse_hud_client, data_source: source_ds, FirstName: 'Zzaged', LastName: 'Zzout', SSN: '999887777', DOB: Date.new(1980, 5, 5)) }
      let!(:inactive_destination) { create(:grda_warehouse_hud_client, data_source: warehouse_ds, FirstName: 'Zzaged', LastName: 'Zzout', SSN: '999887777', DOB: Date.new(1980, 5, 5)) }
      let!(:active_source) { create(:grda_warehouse_hud_client, data_source: source_ds, FirstName: 'Zzcurrent', LastName: 'Zzout', SSN: '111223333', DOB: Date.new(1981, 6, 6)) }
      let!(:active_destination) { create(:grda_warehouse_hud_client, data_source: warehouse_ds, FirstName: 'Zzcurrent', LastName: 'Zzout') }
      let!(:user) { create(:acl_user) }

      before do
        GrdaWarehouse::WarehouseClient.create!(destination_id: inactive_destination.id, source_id: inactive_source.id, data_source_id: source_ds.id, id_in_source: inactive_source.PersonalID)
        GrdaWarehouse::WarehouseClient.create!(destination_id: active_destination.id, source_id: active_source.id, data_source_id: source_ds.id, id_in_source: active_source.PersonalID)
        GrdaWarehouse::ClientRetentionMark.create!(client_id: inactive_source.id, marked_on: Date.current, last_activity_on: 10.years.ago.to_date, retention_years: 7)
      end

      # The report path: an allow-everything policy that only the hidden-client check can narrow.
      def report_name_for(client, as_user: user)
        policy = as_user.reporting_policy_for_project(project_id: nil, mode: :browse, client_id: client.id)
        GrdaWarehouse::PiiProvider.new(client, policy: policy).full_name
      end

      it 'does not find an inactive client by name, but still finds an active one' do
        expect(GrdaWarehouse::Hud::Client.text_search('Zzout').to_a).to eq([active_destination])
      end

      it 'does not find an inactive client by SSN' do
        expect(GrdaWarehouse::Hud::Client.text_search('999-88-7777').to_a).to eq([])
        expect(GrdaWarehouse::Hud::Client.text_search('111-22-3333').to_a).to eq([active_destination])
      end

      it 'still finds an inactive client by DOB and by exact PersonalID' do
        expect(GrdaWarehouse::Hud::Client.text_search('05/05/1980').to_a).to eq([inactive_destination])
        expect(GrdaWarehouse::Hud::Client.text_search(inactive_source.PersonalID).to_a).to eq([inactive_destination])
      end

      it 'excludes an inactive client from strict_search' do
        criteria = { first_name: 'Zzaged', last_name: 'Zzout', ssn: '999887777', dob: nil }

        expect(GrdaWarehouse::Hud::Client.strict_search(criteria, client_scope: GrdaWarehouse::Hud::Client).to_a).to eq([])
      end

      it 'redacts an inactive client under a policy that shows every other name, until the marks are cleared' do
        expect(report_name_for(active_destination)).to eq('Zzcurrent Zzout')
        expect(report_name_for(inactive_destination)).to eq(GrdaWarehouse::PiiProvider::NAME_REDACTED)
        expect(report_name_for(inactive_source)).to eq(GrdaWarehouse::PiiProvider::NAME_REDACTED)

        GrdaWarehouse::ClientRetentionMark.delete_all
        # a fresh User instance, since lookups are memoized per policy context
        expect(report_name_for(inactive_destination, as_user: User.find(user.id))).to eq('Zzaged Zzout')
      end
    end

    describe 'strict_search with HMIS restriction' do
      let!(:hmis_ds) { create(:hmis_primary_data_source) }
      let!(:hmis_user) { create(:hmis_user, data_source: hmis_ds) }
      let!(:restricted_source_client) { create(:hmis_hud_client, data_source: hmis_ds, first_name: 'Zzrestrict', last_name: 'Zzclient', ssn: '999887777', dob: Date.new(1980, 5, 5)) }
      let!(:restricted_destination_client) { create(:grda_warehouse_hud_client) }
      let!(:unrestricted_source_client) { create(:hmis_hud_client, data_source: hmis_ds, first_name: 'Zzopen', last_name: 'Zzclient', ssn: '111223333', dob: Date.new(1981, 6, 6)) }
      let!(:unrestricted_destination_client) { create(:grda_warehouse_hud_client) }

      before do
        GrdaWarehouse::WarehouseClient.create!(destination_id: restricted_destination_client.id, source_id: restricted_source_client.id, data_source_id: hmis_ds.id, id_in_source: restricted_source_client.id.to_s)
        GrdaWarehouse::WarehouseClient.create!(destination_id: unrestricted_destination_client.id, source_id: unrestricted_source_client.id, data_source_id: hmis_ds.id, id_in_source: unrestricted_source_client.id.to_s)
        restricted_source_client.mark_as_restricted!(user: hmis_user)
      end

      it 'excludes a restricted client matching on name and SSN' do
        criteria = { first_name: 'Zzrestrict', last_name: 'Zzclient', ssn: '999887777', dob: nil }

        expect(GrdaWarehouse::Hud::Client.strict_search(criteria, client_scope: GrdaWarehouse::Hud::Client).to_a).to eq([])
      end

      it 'excludes a restricted client matching on name and DOB' do
        criteria = { first_name: 'Zzrestrict', last_name: 'Zzclient', ssn: nil, dob: Date.new(1980, 5, 5) }

        expect(GrdaWarehouse::Hud::Client.strict_search(criteria, client_scope: GrdaWarehouse::Hud::Client).to_a).to eq([])
      end

      it 'excludes a restricted client matching on SSN, DOB, and last name' do
        criteria = { first_name: 'Nomatch', last_name: 'Zzclient', ssn: '999887777', dob: Date.new(1980, 5, 5) }

        expect(GrdaWarehouse::Hud::Client.strict_search(criteria, client_scope: GrdaWarehouse::Hud::Client).to_a).to eq([])
      end

      it 'still returns an unrestricted client matching the same shape of criteria' do
        criteria = { first_name: 'Zzopen', last_name: 'Zzclient', ssn: '111223333', dob: nil }

        expect(GrdaWarehouse::Hud::Client.strict_search(criteria, client_scope: GrdaWarehouse::Hud::Client).to_a).to eq([unrestricted_destination_client])
      end
    end
  end

  describe 'scopes' do
    describe 'age_group' do
      let(:eighteen_to_24_group) do
        GrdaWarehouse::Hud::Client.age_group(start_age: 18, end_age: 24)
      end
      let(:sixty_plus_group) do
        GrdaWarehouse::Hud::Client.age_group(start_age: 60)
      end

      before(:each) do
        @clients = [12, 19, 22, 30, 40, 60, 70].map do |age|
          create(:grda_warehouse_hud_client, DOB: age.years.ago)
        end
      end

      context 'when 18 to 24' do
        it 'has records' do
          expect(eighteen_to_24_group.count).to eq 2
        end
        it 'returns correct clients' do
          expect(eighteen_to_24_group.map(&:DOB)).to be_all do |dob|
            dob <= 18.years.ago && dob >= 24.years.ago
          end
        end
      end
      context 'when 60+' do
        it 'has records' do
          expect(sixty_plus_group.count).to eq 2
        end
        it 'returns correct clients' do
          expect(sixty_plus_group.map(&:DOB)).to be_all do |dob|
            dob <= 60.years.ago
          end
        end
      end
    end
  end

  describe 'consent form release validity' do
    context 'when consent validity is indefinite' do
      before(:each) do
        client.instance_variable_set(:@release_duration, 'Indefinite')
        client_signed_yesterday.instance_variable_set(:@release_duration, 'Indefinite')
        client_signed_2_years_ago_short_consent.instance_variable_set(:@release_duration, 'Indefinite')
      end
      context 'client with signed consent has ' do
        it 'valid consent when signed yesterday' do
          expect(client_signed_yesterday.consent_form_valid?).to be true
        end
        it 'valid consent when signed 2 years ago' do
          expect(client_signed_2_years_ago.consent_form_valid?).to be true
        end
        it 'invalid consent when release not set' do
          expect(client.consent_form_valid?).to be false
        end
        it 'valid consent when release set but consent not signed' do
          client.housing_release_status = client.class.full_release_string
          expect(client.consent_form_valid?).to be true
        end
      end
      it 'there should be three clients with full housing release strings' do
        client_signed_yesterday.save
        client_signed_2_years_ago.save
        client_signed_2_years_ago_short_consent.save

        expect(GrdaWarehouse::Hud::Client.full_housing_release_on_file.count).to eq(3)
      end

      it 'after revoking consent, three should have a full housing release string' do
        client_signed_yesterday.save
        client_signed_2_years_ago.save
        client_signed_2_years_ago_short_consent.save
        GrdaWarehouse::Hud::Client.instance_variable_set(:@release_duration, 'Indefinite')
        GrdaWarehouse::Hud::Client.revoke_expired_consent
        expect(GrdaWarehouse::Hud::Client.full_housing_release_on_file.count).to eq(3)
      end
    end
    context 'when consent validity is one year' do
      before(:each) do
        # consent_validity_period reads release_duration from Config, not the instance
        GrdaWarehouse::Config.first_or_create.update!(release_duration: 'One Year')
        client.instance_variable_set(:@release_duration, 'One Year')
        client_signed_yesterday.instance_variable_set(:@release_duration, 'One Year')
        client_signed_2_years_ago_short_consent.instance_variable_set(:@release_duration, 'One Year')
      end
      context 'client with signed consent has ' do
        it 'valid consent when signed yesterday' do
          expect(client_signed_yesterday.consent_form_valid?).to be true
        end
        it 'invalid consent when signed 2 years ago' do
          expect(client_signed_2_years_ago_short_consent.consent_form_valid?).to be false
        end
        it 'invalid consent when not signed' do
          expect(client.consent_form_valid?).to be false
        end
        it 'invalid consent when release not set' do
          expect(client.consent_form_valid?).to be false
        end
        it 'invalid consent when release set but consent not signed' do
          client.housing_release_status = client.class.full_release_string
          expect(client.consent_form_valid?).to be false
        end
      end
      it 'there should be three clients with full housing release strings' do
        client_signed_yesterday.save
        client_signed_2_years_ago.save
        client_signed_2_years_ago_short_consent.save

        expect(GrdaWarehouse::Hud::Client.full_housing_release_on_file.count).to eq(3)
      end

      it 'after revoking consent, only one should have a full housing release string' do
        client_signed_yesterday.save
        client_signed_2_years_ago.save
        client_signed_2_years_ago_short_consent.save
        GrdaWarehouse::Config.first_or_create.update!(release_duration: 'One Year')
        GrdaWarehouse::Hud::Client.revoke_expired_consent
        expect(GrdaWarehouse::Hud::Client.full_housing_release_on_file.count).to eq(1)
      end
    end

    context 'when consent validity is two years' do
      around { |example| travel_to(Date.new(2026, 10, 5)) { example.run } }
      after { GrdaWarehouse::Config.invalidate_cache }

      before(:each) do
        GrdaWarehouse::Config.first_or_create.update!(release_duration: 'Two Years')
        GrdaWarehouse::Config.invalidate_cache
      end
      context 'client with signed consent has ' do
        it 'valid consent when signed yesterday' do
          expect(client_signed_yesterday.consent_form_valid?).to be true
        end
        it 'valid consent on its expiration date, two years after signing' do
          expect(client_signed_2_years_ago_short_consent.consent_form_valid?).to be true
        end
        it 'invalid consent when signed 3 years ago' do
          expect(client_signed_3_years_ago_short_consent.consent_form_valid?).to be false
        end
        it 'invalid consent when not signed' do
          expect(client.consent_form_valid?).to be false
        end
        it 'invalid consent when release not set' do
          expect(client.consent_form_valid?).to be false
        end
        it 'invalid consent when release set but consent not signed' do
          client.housing_release_status = client.class.full_release_string
          expect(client.consent_form_valid?).to be false
        end
      end
      it 'there should be four clients with full housing release strings' do
        client_signed_yesterday.save
        client_signed_2_years_ago.save
        client_signed_2_years_ago_short_consent.save
        client_signed_3_years_ago_short_consent.save

        expect(GrdaWarehouse::Hud::Client.full_housing_release_on_file.count).to eq(4)
      end

      it 'after revoking consent, only one should have a full housing release string' do
        client_signed_yesterday.save
        # Consent signed exactly two years ago expires tomorrow; back-date so these have expired.
        client_signed_2_years_ago.update(consent_form_signed_on: 2.years.ago.to_date - 1.day)
        client_signed_2_years_ago_short_consent.update(consent_form_signed_on: 2.years.ago.to_date - 1.day)
        client_signed_3_years_ago_short_consent.save

        GrdaWarehouse::Config.first_or_create.update!(release_duration: 'Two Years')
        GrdaWarehouse::Hud::Client.revoke_expired_consent
        expect(GrdaWarehouse::Hud::Client.full_housing_release_on_file.count).to eq(1)
      end
    end

    # Consent signed exactly one year ago is still valid today (`consent_form_valid?` uses >=),
    # so revocation must only clear consent that expired before today.
    describe 'revoke_expired_consent boundary' do
      let(:full_release) { GrdaWarehouse::Hud::Client.full_release_string }
      let!(:signed_one_year_ago_today) { create(:grda_warehouse_hud_client, consent_form_signed_on: 1.year.ago.to_date, housing_release_status: full_release) }
      let!(:signed_one_year_and_a_day_ago) { create(:grda_warehouse_hud_client, consent_form_signed_on: 1.year.ago.to_date - 1.day, housing_release_status: full_release) }

      # A fixed date, so a year-based expiration date is never shifted by Feb 29
      around { |example| travel_to(Date.new(2026, 10, 5)) { example.run } }
      after { GrdaWarehouse::Config.invalidate_cache }

      before do
        GrdaWarehouse::Config.first_or_create.update!(release_duration: 'One Year')
        GrdaWarehouse::Config.invalidate_cache
        GrdaWarehouse::Hud::Client.revoke_expired_consent
      end

      it 'keeps consent that expires today' do
        expect(signed_one_year_ago_today.reload.housing_release_status).to eq(full_release)
      end

      it 'clears consent that expired yesterday' do
        expect(signed_one_year_and_a_day_ago.reload.housing_release_status).to be_nil
      end

      it 'treats consent that expires today as valid in the method and the scope' do
        expect(described_class.find(signed_one_year_ago_today.id).consent_form_valid?).to be true
        expect(described_class.consent_form_valid.where(id: signed_one_year_ago_today.id).exists?).to be true
      end
    end
  end

  describe 'New episode checks' do
    describe 'simple' do
      let!(:warehouse) { create :destination_data_source }
      let!(:source_ds) { create :source_data_source }
      let!(:warehouse_client) { create :fixed_warehouse_client }
      let!(:client_with_enrollments) { warehouse_client.source }

      let(:dates) do
        [
          {
            ProjectType: 0, # ES entry-exit
            EntryDate: '2015-03-04',
            ExitDate: '2015-04-12',
            new_episode_expected: true,
          },
          {
            ProjectType: 13, # RRH no move-in date
            EntryDate: '2015-04-04',
            ExitDate: '2015-05-12',
            new_episode_expected: false,
          },
          {
            ProjectType: 4,
            EntryDate: '2015-06-04',
            ExitDate: '2015-08-12',
            new_episode_expected: false,
          },
          {
            ProjectType: 0, # ES entry-exit
            EntryDate: '2015-07-04',
            ExitDate: '2015-09-12',
            new_episode_expected: false,
          },
          {
            ProjectType: 0, # ES entry-exit
            EntryDate: '2016-03-04',
            ExitDate: '2016-04-12',
            new_episode_expected: true,
          },
        ]
      end

      let!(:enrollments) { create_list :grda_warehouse_hud_enrollment, dates.count, PersonalID: client_with_enrollments.PersonalID, data_source_id: client_with_enrollments.data_source_id }
      let!(:exits) { create_list :hud_exit, dates.count, PersonalID: client_with_enrollments.PersonalID, data_source_id: client_with_enrollments.data_source_id }
      let!(:projects) { create_list :hud_project, dates.count, data_source_id: client_with_enrollments.data_source_id }

      after(:all) do
        # The enrollments and project sequences seem to drift.
        # This ensures we'll have one to test
        FactoryBot.reload
      end

      it 'finds 2 new episodes' do
        GrdaWarehouse::Tasks::IdentifyDuplicates.new.run!
        enrollments.each_with_index do |en, i|
          date = dates[i]
          project = projects[i]
          project.update(ProjectType: date[:ProjectType])

          ex = exits[i]
          ex.enrollment = en
          ex.update(ExitDate: date[:ExitDate])

          en.project = project
          en.exit = ex
          en.update(EntryDate: date[:EntryDate])
        end
        GrdaWarehouse::Tasks::ProjectCleanup.new.run!
        enrollments.each do |en|
          GrdaWarehouse::Tasks::ServiceHistory::Enrollment.find(en.id).rebuild_service_history!
        end

        aggregate_failures 'checking' do
          expect(enrollments.map(&:new_episode?)).to eq(dates.map { |d| d[:new_episode_expected] })
          expect(client_with_enrollments.destination_client.homeless_episodes_between(start_date: '2014-01-01'.to_date, end_date: '2018-01-01'.to_date)).to eq(2)
          expect(client_with_enrollments.destination_client.homeless_episodes_between(start_date: '2015-05-01'.to_date, end_date: '2018-01-01'.to_date)).to eq(2)
        end
      end
    end

    describe 'same-day duplicate enrollments' do
      include_context 'enrollment rollup context'

      let(:destination) { create :hud_client, data_source_id: warehouse_data_source.id, FirstName: 'Dup', LastName: 'Client' }
      let(:source) { create_linked_source_client(destination, first_name: 'Dup', last_name: 'Source') }
      let(:start_date) { Date.new(2019, 1, 1) }
      let(:end_date) { Date.new(2021, 1, 1) }
      let(:residential) { destination.service_history_enrollments.residential.entry.includes(:enrollment).to_a }
      let(:chronic_by_id) do
        destination.service_history_enrollments.entry.
          open_between(start_date: start_date, end_date: end_date).
          hud_homeless(chronic_types_only: true).order(:id).to_a
      end

      before do
        create_enrollment(source, shelter_a, entry: '2020-01-01', exit_date: '2020-01-10')
        create_enrollment(source, shelter_a, entry: '2020-01-01', exit_date: '2020-01-10')
        create_enrollment(source, shelter_a, entry: '2020-06-01', exit_date: '2020-06-05')
        rebuild_service_history!
      end

      it 'counts the duplicated stay once whichever duplicate the query returns first' do
        expect(chronic_by_id.size).to eq(3)
        [chronic_by_id, [chronic_by_id[1], chronic_by_id[0], chronic_by_id[2]]].each do |ordered|
          expect(destination.homeless_episodes_between(start_date: start_date, end_date: end_date, residential_enrollments: residential, chronic_enrollments: ordered)).to eq(2)
          starts = destination.length_of_episodes(start_date: start_date, end_date: end_date, residential_enrollments: residential, chronic_enrollments: ordered).map { |e| e[:start_date] }
          expect(starts).to eq([Date.new(2020, 1, 1), Date.new(2020, 6, 1)])
        end
      end
    end

    describe 'episode counters over several stays' do
      include_context 'enrollment rollup context'

      let(:destination) { create :hud_client, data_source_id: warehouse_data_source.id, FirstName: 'Many', LastName: 'Stays' }
      let(:source) { create_linked_source_client(destination, first_name: 'Many', last_name: 'Source') }
      let(:start_date) { Date.new(2019, 1, 1) }
      let(:end_date) { Date.new(2021, 1, 1) }

      before do
        create_enrollment(source, shelter_a, entry: '2020-01-01', exit_date: '2020-01-10')
        create_enrollment(source, shelter_a, entry: '2020-03-01', exit_date: '2020-03-05')
        create_enrollment(source, shelter_a, entry: '2020-07-01', exit_date: '2020-07-05')
        rebuild_service_history!
      end

      # Counts ClientHistory::Calculator's service-row pluck. length_of_episodes also loads
      # service_history_services through the association (SELECT *), which this skips.
      def calculator_row_loads
        queries = 0
        counter = ->(*, payload) { queries += 1 if payload[:sql].include?('"service_history_services"."literally_homeless"') }
        result = ActiveSupport::Notifications.subscribed(counter, 'sql.active_record') { yield }
        [result, queries]
      end

      it 'homeless_episodes_between loads service rows once for all of the stays' do
        episodes, queries = calculator_row_loads { destination.homeless_episodes_between(start_date: start_date, end_date: end_date) }

        expect(episodes).to eq(2)
        expect(queries).to eq(1)
      end

      it 'length_of_episodes loads service rows once for all of the stays' do
        episodes, queries = calculator_row_loads { destination.length_of_episodes(start_date: start_date, end_date: end_date) }

        expect(episodes).to eq(
          [
            { start_date: Date.new(2020, 1, 1), end_date: Date.new(2020, 3, 4), months: 3 },
            { start_date: Date.new(2020, 7, 1), end_date: Date.new(2020, 7, 4), months: 1 },
          ],
        )
        expect(queries).to eq(1)
      end
    end

    describe 'triggered by ph' do
      let!(:warehouse) { create :destination_data_source }
      let!(:source_ds) { create :source_data_source }
      let!(:warehouse_client) { create :fixed_warehouse_client }
      let!(:client_with_enrollments) { warehouse_client.source }

      let(:dates) do
        [
          {
            ProjectType: 0,
            EntryDate: '2015-03-04',
            ExitDate: '2015-05-22',
            new_episode_expected: true,
          },
          {
            ProjectType: 13, # RRH with move-in date
            EntryDate: '2015-04-04',
            ExitDate: '2015-06-02',
            MoveInDate: '2015-04-08',
            new_episode_expected: false,
          },
          {
            ProjectType: 4,
            EntryDate: '2015-06-04',
            ExitDate: '2015-12-12',
            new_episode_expected: true,
          },
          {
            ProjectType: 0,
            EntryDate: '2015-11-04',
            ExitDate: '2015-12-12',
            new_episode_expected: false,
          },
          {
            ProjectType: 0,
            EntryDate: '2016-03-04',
            ExitDate: '2016-04-12',
            new_episode_expected: false,
          },
        ]
      end

      let!(:enrollments) { create_list :grda_warehouse_hud_enrollment, dates.count, PersonalID: client_with_enrollments.PersonalID, data_source_id: client_with_enrollments.data_source_id }
      let!(:exits) { create_list :hud_exit, dates.count, PersonalID: client_with_enrollments.PersonalID, data_source_id: client_with_enrollments.data_source_id }
      let!(:projects) { create_list :hud_project, dates.count, data_source_id: client_with_enrollments.data_source_id }

      it 'finds 2 new episodes' do
        GrdaWarehouse::Tasks::IdentifyDuplicates.new.run!
        enrollments.each_with_index do |en, i|
          date = dates[i]
          project = projects[i]
          project.update(ProjectType: date[:ProjectType])

          ex = exits[i]
          ex.enrollment = en
          ex.update(ExitDate: date[:ExitDate])

          en.project = project
          en.exit = ex
          en.update(EntryDate: date[:EntryDate])
          en.update(MoveInDate: date[:MoveInDate]) if date[:MoveInDate]
        end
        GrdaWarehouse::Tasks::ProjectCleanup.new.run!
        enrollments.each do |en|
          GrdaWarehouse::Tasks::ServiceHistory::Enrollment.find(en.id).rebuild_service_history!
        end
        aggregate_failures 'checking' do
          expect(enrollments.map(&:new_episode?)).to eq(dates.map { |d| d[:new_episode_expected] })
          expect(client_with_enrollments.destination_client.homeless_episodes_between(start_date: '2014-01-01'.to_date, end_date: '2018-01-01'.to_date)).to eq(2)
          expect(client_with_enrollments.destination_client.homeless_episodes_between(start_date: '2015-05-01'.to_date, end_date: '2018-01-01'.to_date)).to eq(2)
        end
      end
    end

    describe '#invalidate_consent!' do
      context 'when using explicit consent' do
        before do
          GrdaWarehouse::Config.delete_all
          create(:config_b)
          GrdaWarehouse::Config.invalidate_cache
        end

        it 'sets housing_release_status to nil when consent file is removed' do
          client = create(:grda_warehouse_hud_client)
          consent_file = create(:client_file_expanded_consent, client: client)
          expect(client.reload.housing_release_status).to be_present
          expect(client.reload.housing_release_status).to eq(GrdaWarehouse::Config.active_consent_class.full_release_string)
          consent_file.destroy
          client.invalidate_consent!
          expect(client.reload.housing_release_status).to be_nil
        end

        it 'sets housing_release_status to nil when consent file is revoked and hr_status is passed' do
          client = create(:grda_warehouse_hud_client)
          consent_file = create(:client_file_expanded_consent, client: client)
          expect(client.reload.housing_release_status).to eq(GrdaWarehouse::Config.active_consent_class.full_release_string)
          consent_file.update(consent_revoked_at: Time.current)
          # revoked_consent_string is "" for explicit consent, which normalizes to nil
          client.invalidate_consent!(hr_status: GrdaWarehouse::Config.active_consent_class.revoked_consent_string)
          expect(client.reload.housing_release_status).to be_nil
        end

        it 'sets housing_release_status to nil when consent file is revoked and hr_status is not passed' do
          client = create(:grda_warehouse_hud_client)
          consent_file = create(:client_file_expanded_consent, client: client)
          expect(client.reload.housing_release_status).to eq(GrdaWarehouse::Config.active_consent_class.full_release_string)
          consent_file.update(consent_revoked_at: Time.current)
          client.invalidate_consent!
          expect(client.reload.housing_release_status).to be_nil
        end
      end

      context 'when using implied consent' do
        before do
          GrdaWarehouse::Config.delete_all
          create(:config_va)
          GrdaWarehouse::Config.invalidate_cache
        end

        it 'sets housing_release_status for implied consent when no consent file is present' do
          client = create(:grda_warehouse_hud_client)
          consent_file = create(:client_file_expanded_consent, client: client)
          expect(client.reload.housing_release_status).to be_present
          expect(client.reload.housing_release_status).to eq(GrdaWarehouse::Config.active_consent_class.full_release_string)
          consent_file.destroy
          client.invalidate_consent!
          expect(client.reload.housing_release_status).to be_present
          expect(client.reload.housing_release_status).to eq(GrdaWarehouse::Config.active_consent_class.no_release_string)
        end

        it 'sets housing_release_status to revoked_consent_string when consent file is revoked and hr_status is passed' do
          client = create(:grda_warehouse_hud_client)
          consent_file = create(:client_file_expanded_consent, client: client)
          expect(client.reload.housing_release_status).to eq(GrdaWarehouse::Config.active_consent_class.full_release_string)
          consent_file.update(consent_revoked_at: Time.current)
          client.invalidate_consent!(hr_status: GrdaWarehouse::Config.active_consent_class.revoked_consent_string)
          expect(client.reload.housing_release_status).to eq(GrdaWarehouse::Config.active_consent_class.revoked_consent_string)
        end

        it 'defaults to no_release_string when consent file is revoked but hr_status is not passed' do
          client = create(:grda_warehouse_hud_client)
          consent_file = create(:client_file_expanded_consent, client: client)
          expect(client.reload.housing_release_status).to eq(GrdaWarehouse::Config.active_consent_class.full_release_string)
          consent_file.update(consent_revoked_at: Time.current)
          client.invalidate_consent!
          expect(client.reload.housing_release_status).to eq(GrdaWarehouse::Config.active_consent_class.no_release_string)
        end
      end
    end

    describe '.invalidate_consent!' do
      it 'is a no-op when given an empty array' do
        expect { GrdaWarehouse::Hud::Client.invalidate_consent!([]) }.not_to raise_error
      end

      context 'when using explicit consent' do
        before do
          GrdaWarehouse::Config.delete_all
          create(:config_b)
          GrdaWarehouse::Config.invalidate_cache
        end

        it 'clears consent fields for each client' do
          clients = create_list(:grda_warehouse_hud_client, 3)
          clients.each { |c| create(:client_file_expanded_consent, client: c) }

          clients.each { |c| expect(c.reload.consent_form_id).not_to be_nil }

          GrdaWarehouse::Hud::Client.invalidate_consent!(clients.map(&:id))

          clients.each do |c|
            expect(c.reload.consent_form_id).to be_nil
            expect(c.reload.housing_release_status).to be_nil
          end
        end
      end

      context 'when using implied consent' do
        before do
          GrdaWarehouse::Config.delete_all
          create(:config_va)
          GrdaWarehouse::Config.invalidate_cache
        end

        it 'sets housing_release_status for implied consent on each client' do
          clients = create_list(:grda_warehouse_hud_client, 3)
          clients.each { |c| create(:client_file_expanded_consent, client: c) }

          GrdaWarehouse::Hud::Client.invalidate_consent!(clients.map(&:id))

          clients.each do |c|
            expect(c.reload.consent_form_id).to be_nil
            expect(c.reload.housing_release_status).to eq(GrdaWarehouse::Config.active_consent_class.no_release_string)
          end
        end
      end
    end
  end

  describe '#moved_in_with_ph?' do
    include_context 'HUD enrollment builders'

    let(:psh) { create_project(project_type: 3) }
    let(:source_client) { create_client_with_warehouse_link }

    it 'is true on the move-in date' do
      create_enrollment(client: source_client, project: psh, entry_date: Date.current - 30.days, move_in_date: Date.current)

      expect(source_client.moved_in_with_ph?).to be(true)
    end

    it 'is false before the move-in date' do
      create_enrollment(client: source_client, project: psh, entry_date: Date.current - 30.days, move_in_date: Date.tomorrow)

      expect(source_client.moved_in_with_ph?).to be(false)
    end
  end

  describe '#pii_provider' do
    let!(:hmis_ds) { create(:hmis_primary_data_source) }
    let!(:hmis_user) { create(:hmis_user, data_source: hmis_ds) }
    let!(:source_client) { create(:hmis_hud_client, data_source: hmis_ds, first_name: 'Jamie') }
    let!(:destination_client) { create(:grda_warehouse_hud_client, FirstName: 'Jamie') }
    let(:user) { create(:user) }

    before do
      GrdaWarehouse::WarehouseClient.create!(destination_id: destination_client.id, source_id: source_client.id, data_source_id: hmis_ds.id, id_in_source: source_client.id.to_s)
      allow(user).to receive(:policy_for).and_return(GrdaWarehouse::AuthPolicies::AllowPiiPolicy.instance)
    end

    it 'shows PII when the client is not restricted' do
      provider = destination_client.pii_provider(user: user)
      expect(provider.first_name).to eq('Jamie')
    end

    it 'redacts PII when the client is restricted, regardless of the underlying policy' do
      source_client.mark_as_restricted!(user: hmis_user)

      provider = destination_client.pii_provider(user: user)
      expect(provider.first_name).to eq('Name Redacted')
    end

    context 'called on the source client rather than the destination client' do
      # GrdaWarehouse::Hud::Client and Hmis::Hud::Client both map to the `Client` table by id,
      # so the warehouse-side source client is the same row as `source_client`, loaded through
      # the warehouse model that defines #pii_provider.
      let(:warehouse_source_client) { GrdaWarehouse::Hud::Client.find(source_client.id) }

      it 'shows PII when the client is not restricted' do
        provider = warehouse_source_client.pii_provider(user: user)
        expect(provider.first_name).to eq('Jamie')
      end

      it 'redacts PII when the mapped destination client is restricted' do
        source_client.mark_as_restricted!(user: hmis_user)

        provider = warehouse_source_client.pii_provider(user: user)
        expect(provider.first_name).to eq('Name Redacted')
      end
    end

    context 'a destination client with no source clients' do
      let!(:unlinked_destination_client) { create(:grda_warehouse_hud_client, FirstName: 'Jamie') }

      it 'shows PII when the client is not restricted' do
        provider = unlinked_destination_client.pii_provider(user: user)
        expect(provider.first_name).to eq('Jamie')
      end

      it 'redacts PII when the client is restricted directly on its own id' do
        Hmis::RestrictedRecord.create!(
          restrictable_id: unlinked_destination_client.id,
          restrictable_type: 'Hmis::Hud::Client',
          data_source_id: unlinked_destination_client.data_source_id,
          created_by: hmis_user,
        )

        provider = unlinked_destination_client.pii_provider(user: user)
        expect(provider.first_name).to eq('Name Redacted')
      end
    end
  end

  describe '.literally_homeless_last_three_years' do
    let(:homeless_client) { create :hud_client }
    let(:on_date) { Date.current - 2.years }

    def add_days(dates, project_type:, literally_homeless:)
      she = create(:she_entry, client: homeless_client, project_type: project_type)
      Array.wrap(dates).each do |date|
        create(
          :service_history_service,
          client_id: homeless_client.id,
          service_history_enrollment_id: she.id,
          record_type: 'service',
          date: date,
          project_type: project_type,
          homeless: true,
          literally_homeless: literally_homeless,
        )
      end
    end

    before do
      # 10 ES days just before on_date
      add_days((on_date - 10.days..on_date - 1.day).to_a, project_type: 1, literally_homeless: true)
      # An ES day overlapped by TH: inside on_date's three-year window, but more than three years before today
      add_days(on_date - 2.years, project_type: 1, literally_homeless: true)
      add_days(on_date - 2.years, project_type: 2, literally_homeless: false)
    end

    it 'excludes TH days inside the three years before on_date' do
      expect(described_class.literally_homeless_last_three_years(client_id: homeless_client.id, on_date: on_date)).to eq(10)
    end
  end
end
