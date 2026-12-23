###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'

RSpec.describe GrdaWarehouse::Tasks::IdentifyDuplicates, type: :model do
  let(:source_data_source) { create :source_data_source }
  let(:destination_data_source) { create :grda_warehouse_data_source }

  let!(:client_in_source) { create :grda_warehouse_hud_client, data_source: source_data_source }
  let!(:client_in_destination) { create :grda_warehouse_hud_client, data_source: destination_data_source }
  let(:destination_scope) { GrdaWarehouse::Hud::Client.destination }
  let(:user) { create :user }

  # Clients need enrollments or ClientCleanup will delete them
  let!(:organization) { create(:hud_organization, data_source: source_data_source) }
  let!(:project) { create(:hud_project, project_type: 13, organization: organization, data_source: source_data_source) }
  let!(:enrollment) { create(:hud_enrollment, client: client_in_source, project: project, data_source: source_data_source, entry_date: 1.weeks.ago) }

  describe 'When matching is enabled' do
    before(:all) { GrdaWarehouse::Utility.clear! }
    after(:each) { @config.invalidate_cache }

    before(:each) do
      # Enable de-duplication (the default)
      @config = GrdaWarehouse::Config.first_or_create
      @config.update(enable_auto_deduplication: true)
    end

    # The scenarios that go through find_merge_candidates_for_match_existing run on both paths.
    # TODO: remove the legacy pass with the legacy existing-match methods
    [false, true].each do |use_query_matcher|
      context "with #{described_class::FEATURE_FLAG_QUERY_MATCHER_FOR_EXISTING} #{use_query_matcher ? 'on' : 'off'}" do
        before(:each) do
          AppConfigProperty.create!(key: described_class::FEATURE_FLAG_QUERY_MATCHER_FOR_EXISTING, value: true) if use_query_matcher
        end

        describe 'source client threshold' do
          before(:each) do
            # We want to know the PPI data for this client, so set it specifically
            client_in_source.update(first_name: 'A', last_name: 'Client', dob: '2000-01-01', ssn: 'XXXXX1234')
            # Clear out the existing destination client, this will be generated for `client_in_source` later in the test
            client_in_destination.destroy
          end
          it 'never creates more than the maximum number of source clients' do
            number_sample_clients = 125

            # Generating n unique clients that won't match the existing client or each other.
            # We are generating `number_sample_clients` - 1 because we are using the existing client (`client_in_source`)
            # as a baseline. This will bring our total number of clients to `number_sample_clients`.
            (1..(number_sample_clients - 1)).each do |n|
              client = create :grda_warehouse_hud_client, data_source: source_data_source
              date = Date.new(2000, 1, 1) + n.days - n.months
              str_n = n.to_s.rjust(4, '0')
              ssn = "#{str_n.last(3)}#{str_n.last(2)}#{str_n.last(4)}"
              client.update(first_name: "client_#{n}", last_name: 'Test', dob: date, ssn: ssn)
            end

            GrdaWarehouse::Tasks::IdentifyDuplicates.new.run!
            GrdaWarehouse::Tasks::IdentifyDuplicates.new.match_existing!

            # Test that each unique client received a destination client
            expect(GrdaWarehouse::Hud::Client.destination.count).to eq(number_sample_clients)
            expect(GrdaWarehouse::WarehouseClient.count).to eq(number_sample_clients)

            # Update the n unique clients so that they all match the baseline client.
            (1..(number_sample_clients - 1)).each do |n|
              str_n = n.to_s.rjust(4, '0')
              ssn = "#{str_n.last(3)}#{str_n.last(2)}#{str_n.last(4)}"
              client = GrdaWarehouse::Hud::Client.source.find_by(SSN: ssn)
              client.update(first_name: 'A', last_name: 'Client', dob: '2000-01-01', ssn: 'XXXXX1234')
            end

            GrdaWarehouse::Tasks::IdentifyDuplicates.new.run!
            GrdaWarehouse::Tasks::IdentifyDuplicates.new.match_existing!

            # # The code below will calculate the number of expected destination clients in the case that MAX_SOURCE_CLIENTS changes enough to affect this number
            # expected_number_destination_clients = ((number_sample_clients * 1.0) / GrdaWarehouse::Tasks::IdentifyDuplicates::MAX_SOURCE_CLIENTS).ceil

            # With MAX_SOURCE_CLIENTS set to 50, we are expecting 3 destination clients. 2 with 50 source clients and 1 with 25 source clients.
            # We are setting this specifically instead of using the calculated number in case `MAX_SOURCE_CLIENTS` gets set to a number larger than
            # `number_sample_clients`. If that happened, we wouldn't be reaching the threshold for the number of source clients that we are testing.
            expected_number_destination_clients = 3

            destination_clients = GrdaWarehouse::Hud::Client.destination.to_a
            source_client_counts = destination_clients.map { |client| [client.id, client.source_clients.count] }.to_h
            min_expected = number_sample_clients - (GrdaWarehouse::Tasks::IdentifyDuplicates::MAX_SOURCE_CLIENTS * (expected_number_destination_clients - 1))
            max_expected = GrdaWarehouse::Tasks::IdentifyDuplicates::MAX_SOURCE_CLIENTS
            max_value = source_client_counts.values.max
            min_value = source_client_counts.values.min
            aggregate_failures do
              expect(source_client_counts.count).to eq(expected_number_destination_clients)
              expect(GrdaWarehouse::WarehouseClient.count).to eq(number_sample_clients)
              expect(source_client_counts.values.sum).to eq(number_sample_clients)
              # Allow for some flexibility.  We calculate the number of source clients before actually merging, so sometimes
              # it is off by one.
              # We don't really care as long as we don't have run-away matches
              expect(max_value).to be <= max_expected + 2
              expect(min_value).to be >= min_expected - 2
            end
          end
        end

        describe '#find_merge_candidates_for_match_existing' do
          it 'treats pairs found by multiple heuristics as a single candidate' do
            destination_a = create(:grda_warehouse_hud_client, data_source: destination_data_source)
            destination_b = create(:grda_warehouse_hud_client, data_source: destination_data_source)
            source_a = create(:grda_warehouse_hud_client, data_source: source_data_source)
            source_b = create(:grda_warehouse_hud_client, data_source: source_data_source)

            create(:warehouse_client, source_id: source_a.id, destination_id: destination_a.id)
            create(:warehouse_client, source_id: source_b.id, destination_id: destination_b.id)

            [source_a, source_b].each do |client|
              client.update(SSN: '246810123', FirstName: 'Alex', LastName: 'Doe', DOB: '1985-05-05')
            end

            result = described_class.new(run_post_processing: false).send(:find_merge_candidates_for_match_existing)
            root, child = [destination_a.id, destination_b.id].minmax

            expect(result).to eq({ root => [child] })
          end

          it 'sends the existing-match queries through the chosen path' do
            matcher = GrdaWarehouse::Tasks::IdentifyDuplicatesQueryMatcher
            matcher_methods = [:for_ssn_matches, :for_name_matches, :for_dob_matches]
            matcher_methods.each do |matcher_method|
              allow(matcher).to receive(matcher_method).and_call_original
            end
            processor = described_class.new(run_post_processing: false)

            processor.send(:find_merge_candidates_for_match_existing)

            matcher_methods.each do |matcher_method|
              if use_query_matcher
                expect(matcher).to have_received(matcher_method).with(match_type: :existing)
              else
                expect(matcher).not_to have_received(matcher_method)
              end
            end
          end
        end
      end
    end

    # Runs once: run! already links both sources to one destination, so match_existing! has nothing to merge.
    # After a split the pair is only kept apart by the split-history filter, which is shared by both
    # existing-match paths; the matcher path would pass vacuously if it found no pair.
    describe 'find merge candidates for two identical source clients' do
      let!(:client_two_in_source) { create :grda_warehouse_hud_client, data_source: source_data_source }
      let!(:warehouse_data_source) { create :destination_data_source }

      before(:each) do
        processor = GrdaWarehouse::Tasks::IdentifyDuplicates.new(run_post_processing: false)
        processor.run!
        processor.match_existing!
      end

      it 'merged client and client 2 into a single destination client' do
        expect(client_in_source.destination_client.id).to eq(client_two_in_source.destination_client.id)
        expect(GrdaWarehouse::Hud::Client.destination.count).to eq(1)
      end

      describe 'merge processing after a split' do
        it 'sees two destination clients after split' do
          expect { split_client }.to change(destination_scope, :count).from(1).to(2)
        end

        it 'does not re-merge the split clients' do
          expect do
            split_client
            GrdaWarehouse::Tasks::IdentifyDuplicates.new(run_post_processing: false).match_existing!
          end.to change(destination_scope, :count).from(1).to(2)
        end
      end
    end

    describe 'existing-match path flag' do
      let(:flag_key) { described_class::FEATURE_FLAG_QUERY_MATCHER_FOR_EXISTING }
      let(:processor) { described_class.new(run_post_processing: false) }

      def legacy_existing_match?(processor)
        processor.send(:legacy_existing_match?)
      end

      it 'uses legacy when the row is missing' do
        expect(legacy_existing_match?(processor)).to be true
      end

      it 'uses legacy when the value is false' do
        # The model's presence validation rejects false, so write the row directly
        AppConfigProperty.new(key: flag_key, value: false).save!(validate: false)

        expect(legacy_existing_match?(processor)).to be true
      end

      it 'uses legacy when the value is the string "true"' do
        AppConfigProperty.create!(key: flag_key, value: 'true')

        expect(legacy_existing_match?(processor)).to be true
      end

      it 'uses the query matcher when the value is JSON true' do
        AppConfigProperty.create!(key: flag_key, value: true)

        expect(legacy_existing_match?(processor)).to be false
      end

      it 'reads the flag once per instance' do
        expect(legacy_existing_match?(processor)).to be true

        AppConfigProperty.create!(key: flag_key, value: true)

        expect(legacy_existing_match?(processor)).to be true
      end
    end

    describe 'match_existing! merge loop' do
      let(:processor) { described_class.new(run_post_processing: false) }
      let!(:destination_a) { create :grda_warehouse_hud_client, data_source: destination_data_source }
      let!(:destination_b) { create :grda_warehouse_hud_client, data_source: destination_data_source }
      let!(:destination_c) { create :grda_warehouse_hud_client, data_source: destination_data_source }
      let!(:source_b) { create :grda_warehouse_hud_client, data_source: source_data_source }
      let!(:source_c) { create :grda_warehouse_hud_client, data_source: source_data_source }

      before(:each) do
        create(:warehouse_client, source_id: source_b.id, destination_id: destination_b.id)
        create(:warehouse_client, source_id: source_c.id, destination_id: destination_c.id)
        allow(Sentry).to receive(:capture_exception_with_info)
      end

      it 'skips a destination that no longer has source clients and merges the rest' do
        destination_d = create :grda_warehouse_hud_client, data_source: destination_data_source
        source_d = create :grda_warehouse_hud_client, data_source: source_data_source
        create(:warehouse_client, source_id: source_d.id, destination_id: destination_d.id)
        # destination_a has no source clients, as if a concurrent merge emptied it after candidates were found
        allow(processor).to receive(:find_merge_candidates_for_match_existing).and_return(
          {
            destination_a.id => [destination_b.id],
            destination_c.id => [destination_d.id],
          },
        )

        expect { processor.match_existing! }.not_to raise_error

        aggregate_failures do
          expect(source_b.reload.destination_client.id).to eq(destination_b.id)
          expect(source_d.reload.destination_client.id).to eq(destination_c.id)
          expect(Sentry).not_to have_received(:capture_exception_with_info)
        end
      end

      it 'reports a failed merge and continues with the remaining pairs' do
        create(:warehouse_client, source_id: client_in_source.id, destination_id: destination_a.id)
        allow(processor).to receive(:find_merge_candidates_for_match_existing).and_return(
          { destination_a.id => [destination_b.id, destination_c.id] },
        )
        allow_any_instance_of(GrdaWarehouse::Hud::Client).to receive(:merge_from).and_wrap_original do |original, other_client, **kwargs|
          raise ActiveRecord::QueryCanceled, 'canceling statement due to statement timeout' if other_client.id == destination_b.id

          original.call(other_client, **kwargs)
        end

        expect { processor.match_existing! }.not_to raise_error

        aggregate_failures do
          expect(Sentry).to have_received(:capture_exception_with_info).
            with(instance_of(ActiveRecord::QueryCanceled), info: { source_id: destination_b.id, destination_id: destination_a.id })
          expect(source_b.reload.destination_client.id).to eq(destination_b.id)
          expect(source_c.reload.destination_client.id).to eq(destination_a.id)
        end
      end
    end

    describe 'restores previously deleted destination client if the source client returns' do
      let!(:deleted_in_source) { create :grda_warehouse_hud_client, data_source: source_data_source, DateDeleted: Time.current }
      let!(:deleted_in_destination) { create :grda_warehouse_hud_client, data_source: destination_data_source, DateDeleted: Time.current }
      let!(:warehouse_client_for_deleted_pair) { create :warehouse_client, source_id: deleted_in_source.id, destination_id: deleted_in_destination.id }

      let!(:first_warehouse_client) { create :warehouse_client, source_id: client_in_source.id, destination_id: client_in_destination.id }

      let!(:second_deleted_in_source) { create :grda_warehouse_hud_client, data_source: source_data_source, DateDeleted: Time.current }
      let!(:second_deleted_in_destination) { create :grda_warehouse_hud_client, data_source: destination_data_source, DateDeleted: Time.current }
      let!(:warehouse_client_for_second_deleted_pair) { create :warehouse_client, source_id: second_deleted_in_source.id, destination_id: second_deleted_in_destination.id }

      it 'only has one Destination and source client' do
        expect(GrdaWarehouse::Hud::Client.source.count).to eq(1)
        expect(GrdaWarehouse::Hud::Client.destination.count).to eq(1)
      end
      describe 'after running restore_previously_deleted_destinations' do
        before do
          GrdaWarehouse::Tasks::IdentifyDuplicates.new.send(:restore_previously_deleted_destinations)
        end
        it 'only has one Destination and source client' do
          expect(GrdaWarehouse::Hud::Client.source.count).to eq(1)
          expect(GrdaWarehouse::Hud::Client.destination.count).to eq(1)
        end
      end
      describe 'after restoring the source client and then running restore_previously_deleted_destinations' do
        before do
          deleted_in_source.update(DateDeleted: nil)
          GrdaWarehouse::Tasks::IdentifyDuplicates.new.send(:restore_previously_deleted_destinations)
        end
        it 'only has one Destination and source client' do
          expect(GrdaWarehouse::Hud::Client.source.count).to eq(2)
          expect(GrdaWarehouse::Hud::Client.destination.count).to eq(2)
        end
        it 'does not restore still deleted pair' do
          expect(GrdaWarehouse::Hud::Client.source.only_deleted.count).to eq(1)
          expect(GrdaWarehouse::Hud::Client.source.only_deleted.pluck(:id)).to eq([second_deleted_in_source.id])
          expect(GrdaWarehouse::Hud::Client.destination.only_deleted.count).to eq(1)
          expect(GrdaWarehouse::Hud::Client.destination.only_deleted.pluck(:id)).to eq([second_deleted_in_destination.id])
        end
      end
    end

    # Exercise matching against an existing destination client
    describe 'running identify_duplicates' do
      before do
        GrdaWarehouse::Tasks::IdentifyDuplicates.new.identify_duplicates
      end
      it 'runs without error and generates one warehouse client record' do
        expect(GrdaWarehouse::WarehouseClient.count).to eq(1)
      end
      describe 'second run' do
        let!(:new_source_client) { create :grda_warehouse_hud_client, data_source: source_data_source, SSN: '123445678' }
        before do
          GrdaWarehouse::Tasks::IdentifyDuplicates.new.identify_duplicates
        end
        it 'runs without error a second time and connects the new client to the existing destination client' do
          aggregate_failures do
            expect(GrdaWarehouse::WarehouseClient.count).to eq(2)
            expect(GrdaWarehouse::Hud::Client.destination.count).to eq(1)
            ids_from_warehouse_clients = GrdaWarehouse::WarehouseClient.pluck(:source_id, :destination_id).sort
            ids_from_clients = [
              [client_in_source.id, client_in_destination.id],
              [new_source_client.id, client_in_destination.id],
            ].sort
            expect(ids_from_warehouse_clients).to eq(ids_from_clients)
          end
        end
      end
    end

    describe 'identify_duplicates unprocessed snapshot' do
      let(:processor) { GrdaWarehouse::Tasks::IdentifyDuplicates.new(run_post_processing: false) }

      it 'looks up the unprocessed ids once per run' do
        allow(GrdaWarehouse::WarehouseClient).to receive(:pluck).and_call_original
        expect(GrdaWarehouse::WarehouseClient).to receive(:pluck).with(:source_id).once.and_call_original

        processor.identify_duplicates
      end

      it 'leaves a source client created after matching for the next run' do
        late_client = nil
        allow(processor).to receive(:matched_destinations_by_source_id).and_wrap_original do |original|
          matched_destinations = original.call
          late_client = create :grda_warehouse_hud_client, data_source: source_data_source
          matched_destinations
        end

        processor.identify_duplicates

        aggregate_failures do
          expect(GrdaWarehouse::WarehouseClient.where(source_id: client_in_source.id)).to exist
          expect(GrdaWarehouse::WarehouseClient.where(source_id: late_client.id)).not_to exist
          expect(GrdaWarehouse::IdentifyDuplicatesLog.last.to_match).to eq(1)
        end
      end

      it 'sees clients created since the previous run on the same instance' do
        processor.identify_duplicates
        next_client = create :grda_warehouse_hud_client, data_source: source_data_source

        processor.identify_duplicates

        expect(GrdaWarehouse::WarehouseClient.where(source_id: next_client.id)).to exist
      end
    end

    describe 'identify_duplicates with a concurrently linked source' do
      let(:processor) { GrdaWarehouse::Tasks::IdentifyDuplicates.new(run_post_processing: false) }

      it 'skips a source that was linked after the unprocessed list was computed' do
        # The list still names the source, but a per-client run has linked it in the meantime.
        allow(processor).to receive(:unprocessed_ids).and_return([client_in_source.id])
        create :warehouse_client, source: client_in_source, destination: client_in_destination, data_source: source_data_source

        expect { processor.identify_duplicates }.
          to not_change(destination_scope, :count).
          and not_change(GrdaWarehouse::WarehouseClient, :count)
      end
    end

    describe '.enqueue_full_run!' do
      let(:full_runs) { Delayed::Job.jobs_for_class('GrdaWarehouse::Tasks::IdentifyDuplicates').jobs_for_class('run!') }

      before { Delayed::Job.jobs_for_class('GrdaWarehouse::Tasks::IdentifyDuplicates').delete_all }

      it 'makes the run available immediately when no run_at is given' do
        described_class.enqueue_full_run!

        expect(full_runs.sole.run_at).to be <= Time.current
      end
    end

    describe '#run!' do
      let(:processor) { GrdaWarehouse::Tasks::IdentifyDuplicates.new(run_post_processing: false) }
      let(:full_runs) { Delayed::Job.jobs_for_class('GrdaWarehouse::Tasks::IdentifyDuplicates').jobs_for_class('run!') }

      before { Delayed::Job.jobs_for_class('GrdaWarehouse::Tasks::IdentifyDuplicates').delete_all }

      it 'links unprocessed clients and does not enqueue a full run' do
        expect { processor.run! }.to change(GrdaWarehouse::WarehouseClient, :count).by(1)

        expect(Delayed::Job.jobs_for_class('GrdaWarehouse::Tasks::IdentifyDuplicates').count).to eq(0)
      end

      it 'links unprocessed clients while a delayed full run is waiting' do
        described_class.enqueue_full_run!(run_at: 5.minutes.from_now)

        expect { processor.run! }.to change(GrdaWarehouse::WarehouseClient, :count).by(1)
      end

      context 'when the advisory lock is held' do
        before do
          allow(GrdaWarehouseBase).to receive(:with_advisory_lock).
            with('identify_duplicates', hash_including(timeout_seconds: GrdaWarehouse::Tasks::IdentifyDuplicates::PER_CLIENT_LOCK_TIMEOUT_SECONDS)).
            and_return(false)
        end

        it 'enqueues a full run instead of skipping' do
          expect { processor.run! }.to not_change(GrdaWarehouse::WarehouseClient, :count)

          expect(full_runs.count).to eq(1)
        end

        it 'sends the already running message when notifications are on' do
          notifier = instance_double(ApplicationNotifier, ping: nil)
          processor.instance_variable_set(:@notifier, notifier)
          processor.instance_variable_set(:@send_notifications, true)

          processor.run!

          expect(notifier).to have_received(:ping).with('Identify duplicates already running, enqueueing a full run instead.').once
        end

        it 'delays the replacement when the blocked run is itself a running job' do
          described_class.enqueue_full_run!
          running = full_runs.sole
          running.update!(locked_at: Time.current, locked_by: 'worker')

          processor.run!

          replacement = full_runs.where.not(id: running.id).sole
          expect(replacement.run_at).to be_within(5.seconds).of(5.minutes.from_now)
          expect(replacement.queue).to eq(ENV.fetch('DJ_LONG_QUEUE_NAME', :long_running).to_s)
        end

        it 'does not enqueue another run while a delayed one is waiting' do
          processor.run!

          expect { processor.run! }.to not_change(full_runs, :count).from(1)
        end

        it 'enqueues a replacement when the earlier full run failed' do
          described_class.enqueue_full_run!
          failed = full_runs.sole
          failed.update!(failed_at: Time.current)

          processor.run!

          expect(full_runs.where.not(id: failed.id).count).to eq(1)
        end
      end
    end

    describe '#ensure_source_client_linked!' do
      let(:processor) { GrdaWarehouse::Tasks::IdentifyDuplicates.new(run_post_processing: false) }
      let(:warehouse_client) { GrdaWarehouse::WarehouseClient.find_by(source_id: client_in_source.id) }
      let(:last_log) { GrdaWarehouse::IdentifyDuplicatesLog.order(:id).last }

      def set_pii(client, first_name:, last_name:, ssn:, dob:)
        client.update_columns(FirstName: first_name, LastName: last_name, SSN: ssn, DOB: dob)
      end

      before { set_pii(client_in_source, first_name: 'Ada', last_name: 'Lovelace', ssn: '212345678', dob: '1985-03-04') }

      shared_examples 'creates a new destination' do
        it 'creates a destination in the warehouse data source and links the source to it' do
          expect { processor.ensure_source_client_linked!(client_in_source.id) }.
            to change(destination_scope, :count).by(1).
            and change(GrdaWarehouse::WarehouseClient, :count).by(1)

          expect(warehouse_client.destination_id).not_to eq(client_in_destination.id)
          expect(client_in_source.reload.destination_client.data_source_id).to eq(destination_data_source.id)
          expect(warehouse_client.id_in_source).to eq(client_in_source.PersonalID)
          expect(last_log).to have_attributes(to_match: 1, matched: 0, new_created: 1)
        end
      end

      shared_examples 'links to the existing destination' do
        it 'links the source without creating a destination' do
          expect { processor.ensure_source_client_linked!(client_in_source.id) }.
            to change(GrdaWarehouse::WarehouseClient, :count).by(1).
            and not_change(destination_scope, :count)

          expect(warehouse_client.destination_id).to eq(client_in_destination.id)
          expect(last_log).to have_attributes(to_match: 1, matched: 1, new_created: 0)
        end
      end

      context 'when no destination shares two of SSN, name, and DOB' do
        before { set_pii(client_in_destination, first_name: 'Grace', last_name: 'Hopper', ssn: '312345678', dob: '1985-03-04') }
        include_examples 'creates a new destination'
      end

      context 'when a destination matches by SSN and DOB' do
        before { set_pii(client_in_destination, first_name: 'Other', last_name: 'Person', ssn: '212345678', dob: '1985-03-04') }
        include_examples 'links to the existing destination'
      end

      context 'when a destination matches by SSN and name' do
        before { set_pii(client_in_destination, first_name: 'Ada', last_name: 'Lovelace', ssn: '212345678', dob: '1970-01-01') }
        include_examples 'links to the existing destination'
      end

      context 'when a destination matches by DOB and a name that differs only in case, punctuation, and accents' do
        before { set_pii(client_in_destination, first_name: ' adá ', last_name: 'love-lace', ssn: nil, dob: '1985-03-04') }
        include_examples 'links to the existing destination'
      end

      context 'when a placeholder SSN is the only second match' do
        before do
          set_pii(client_in_source, first_name: 'Zed', last_name: 'Zeta', ssn: '123456789', dob: '1985-03-04')
          set_pii(client_in_destination, first_name: 'Ada', last_name: 'Lovelace', ssn: '123456789', dob: '1985-03-04')
        end
        include_examples 'creates a new destination'
      end

      context 'when a DOB from 1920 is the only second match' do
        before do
          set_pii(client_in_source, first_name: 'Zed', last_name: 'Zeta', ssn: '212345678', dob: '1920-06-01')
          set_pii(client_in_destination, first_name: 'Ada', last_name: 'Lovelace', ssn: '212345678', dob: '1920-06-01')
        end
        include_examples 'creates a new destination'
      end

      context 'when the only matching destination is soft-deleted' do
        before do
          set_pii(client_in_destination, first_name: 'Ada', last_name: 'Lovelace', ssn: '212345678', dob: '1985-03-04')
          client_in_destination.update_columns(DateDeleted: 1.day.ago)
        end

        it 'creates a new destination' do
          expect { processor.ensure_source_client_linked!(client_in_source.id) }.to change(GrdaWarehouse::WarehouseClient, :count).by(1)
          expect(warehouse_client.destination_id).not_to eq(client_in_destination.id)
        end
      end

      context 'when another source client has identical PII' do
        before do
          set_pii(client_in_destination, first_name: 'Other', last_name: 'Person', ssn: '312345678', dob: '1970-01-01')
          create :grda_warehouse_hud_client, data_source: source_data_source, FirstName: 'Ada', LastName: 'Lovelace', SSN: '212345678', DOB: '1985-03-04'
        end
        include_examples 'creates a new destination'
      end

      context 'when several destinations match' do
        let!(:second_destination) do
          create :grda_warehouse_hud_client, data_source: destination_data_source, FirstName: 'Ada', LastName: 'Lovelace', SSN: '212345678', DOB: '1985-03-04'
        end
        before { set_pii(client_in_destination, first_name: 'Ada', last_name: 'Lovelace', ssn: '212345678', dob: '1985-03-04') }

        it 'links to the highest destination id, as the full run does' do
          processor.ensure_source_client_linked!(client_in_source.id)

          expect(warehouse_client.destination_id).to eq([client_in_destination.id, second_destination.id].max)
        end
      end

      context 'when linking to an existing destination' do
        # Name + DOB match (2 of 3 criteria); SSN is left blank so the fill-in below is meaningful.
        before { set_pii(client_in_destination, first_name: 'Ada', last_name: 'Lovelace', ssn: nil, dob: '1985-03-04') }

        it 'fills missing PII on the destination without overwriting existing values' do
          processor.ensure_source_client_linked!(client_in_source.id)

          expect(client_in_destination.reload).to have_attributes(SSN: '212345678', FirstName: 'Ada', LastName: 'Lovelace')
        end

        it 'invalidates the destination service history' do
          create :grda_warehouse_warehouse_clients_processed, client: client_in_destination

          processor.ensure_source_client_linked!(client_in_source.id)

          expect(client_in_destination.reload.processed_service_history).to be_nil
        end

        it 'marks the destination dirty for CE' do
          allow_any_instance_of(Hmis::Ce::Configuration).to receive(:enabled?).and_return(true)

          processor.ensure_source_client_linked!(client_in_source.id)

          expect(Hmis::Ce::ChangeMarker.where(trackable_type: 'GrdaWarehouse::Hud::Client', trackable_id: client_in_destination.id)).to exist
        end

        it 'marks the open household members of the destination dirty for CE' do
          allow_any_instance_of(Hmis::Ce::Configuration).to receive(:enabled?).and_return(true)
          enrollment.update!(HouseholdID: 'HH1')
          partner_source = create :grda_warehouse_hud_client, data_source: source_data_source
          partner_destination = create :grda_warehouse_hud_client, data_source: destination_data_source
          create :warehouse_client, source: partner_source, destination: partner_destination, data_source: source_data_source
          create :hud_enrollment, client: partner_source, project: project, data_source: source_data_source, entry_date: 1.week.ago, HouseholdID: 'HH1'

          processor.ensure_source_client_linked!(client_in_source.id)

          expect(Hmis::Ce::ChangeMarker.clients.pluck(:trackable_id)).to include(partner_destination.id)
        end

        it 'queues a background service history rebuild for the destination' do
          Delayed::Job.jobs_for_class('GrdaWarehouse::Tasks::ServiceHistory::Add').delete_all

          processor.ensure_source_client_linked!(client_in_source.id)

          job = Delayed::Job.jobs_for_class('GrdaWarehouse::Tasks::ServiceHistory::Add').jobs_for_class('queue_clients').first
          expect(job).to be_present
          expect(job.handler).to include("- #{client_in_destination.id}\n")
          expect(job.queue).to eq(ENV.fetch('DJ_LONG_QUEUE_NAME', 'long_running'))
        end
      end

      context 'when auto deduplication is disabled' do
        before do
          @config.update(enable_auto_deduplication: false)
          @config.invalidate_cache
          set_pii(client_in_destination, first_name: 'Ada', last_name: 'Lovelace', ssn: '212345678', dob: '1985-03-04')
        end
        include_examples 'creates a new destination'
      end

      context 'when there is nothing to do' do
        it 'is a no-op for a source that is already linked' do
          create :warehouse_client, source: client_in_source, destination: client_in_destination, data_source: source_data_source

          expect { processor.ensure_source_client_linked!(client_in_source.id) }.
            to not_change(GrdaWarehouse::WarehouseClient, :count).
            and not_change(destination_scope, :count).
            and not_change(GrdaWarehouse::IdentifyDuplicatesLog, :count).
            and not_change(Delayed::Job, :count)
        end

        it 'is a no-op for a soft-deleted source' do
          client_in_source.update_columns(DateDeleted: 1.day.ago)

          expect { processor.ensure_source_client_linked!(client_in_source.id) }.to not_change(GrdaWarehouse::WarehouseClient, :count)
        end

        it 'is a no-op for a destination client id' do
          expect { processor.ensure_source_client_linked!(client_in_destination.id) }.to not_change(GrdaWarehouse::WarehouseClient, :count)
        end

        it 'is a no-op for an unknown id' do
          expect { processor.ensure_source_client_linked!(-1) }.to not_change(GrdaWarehouse::WarehouseClient, :count)
        end
      end

      context 'when the same instance then runs a full run' do
        let!(:second_client_in_source) { create :grda_warehouse_hud_client, data_source: source_data_source }

        it 'links the remaining unprocessed clients, not just the one it was given' do
          processor.ensure_source_client_linked!(client_in_source.id)

          expect { processor.run! }.to change { GrdaWarehouse::WarehouseClient.where(source_id: second_client_in_source.id).count }.by(1)
        end
      end

      context 'when the advisory lock is held by a full run' do
        before do
          allow(GrdaWarehouseBase).to receive(:with_advisory_lock).
            with('identify_duplicates', hash_including(timeout_seconds: GrdaWarehouse::Tasks::IdentifyDuplicates::PER_CLIENT_LOCK_TIMEOUT_SECONDS)).
            and_return(false)
          Delayed::Job.jobs_for_class('GrdaWarehouse::Tasks::IdentifyDuplicates').delete_all
        end

        it 'enqueues a delayed full run instead of linking' do
          expect { processor.ensure_source_client_linked!(client_in_source.id) }.to not_change(GrdaWarehouse::WarehouseClient, :count)

          job = Delayed::Job.jobs_for_class('GrdaWarehouse::Tasks::IdentifyDuplicates').jobs_for_class('run!').sole
          expect(job.run_at).to be_within(5.seconds).of(5.minutes.from_now)
        end

        it 'does not enqueue a second full run when one is waiting' do
          processor.ensure_source_client_linked!(client_in_source.id)

          expect { processor.ensure_source_client_linked!(client_in_source.id) }.to not_change(Delayed::Job, :count)
        end
      end
    end

    describe 'When the client has non-ascii characters in their name' do
      before do
        client_in_destination.update(first_name: 'José')
        client_in_source.update(first_name: 'José')
        GrdaWarehouse::Tasks::IdentifyDuplicates.new.identify_duplicates
      end
      it 'runs without error and generates one warehouse client record' do
        expect(GrdaWarehouse::WarehouseClient.count).to eq(1)
      end
      describe 'second run' do
        let!(:new_source_client) { create :grda_warehouse_hud_client, data_source: source_data_source, first_name: 'Jose' }
        before do
          # identify duplicates is setup to "transliterate" so sees Jose and José as the same
          GrdaWarehouse::Tasks::IdentifyDuplicates.new.identify_duplicates
        end
        it 'does not connect the new client to the existing destination client' do
          aggregate_failures do
            expect(GrdaWarehouse::WarehouseClient.count).to eq(2)
            expect(GrdaWarehouse::Hud::Client.destination.count).to eq(1)
            expect(client_in_destination.source_client_ids).to include(new_source_client.id)
          end
        end
      end
    end

    describe 'merge chain processing' do
      describe 'group_merge_chains' do
        it 'groups related clients into chains' do
          candidates = {
            [1, 2] => 2,
            [2, 3] => 2,
            [4, 5] => 2,
          }

          chains = subject.send(:group_merge_chains, candidates)
          expect(chains).to eq(
            {
              1 => [2, 3],
              4 => [5],
            },
          )
        end

        it 'handles circular references' do
          candidates = {
            [1, 2] => 2,
            [2, 3] => 2,
            [3, 1] => 2,
          }

          chains = subject.send(:group_merge_chains, candidates)
          expect(chains).to eq(
            {
              1 => [2, 3],
            },
          )
        end
      end

      describe 'split_chains_on_max_source' do
        it 'splits chains that would exceed max source clients' do
          candidates = {
            1 => [2, 3, 4, 5],
          }
          counts = {
            1 => 45,
            2 => 3,
            3 => 2,
            4 => 1,
            5 => 1,
          }

          new_chains = subject.send(:split_chains_on_max_source, candidates: candidates, counts: counts)
          expect(new_chains).to eq(
            {
              1 => [2, 3],
              4 => [5],
            },
          )
        end

        it 'handles chains that are all under the limit' do
          candidates = {
            1 => [2, 3],
          }
          counts = {
            1 => 10,
            2 => 5,
            3 => 5,
          }

          new_chains = subject.send(:split_chains_on_max_source, candidates: candidates, counts: counts)
          expect(new_chains).to eq(
            {
              1 => [2, 3],
            },
          )
        end
      end
    end

    describe 'source client threshold' do
      describe 'will_exceed_source_counts?' do
        it 'returns true when adding would exceed max' do
          counts = {
            1 => 45,
            2 => 6,
          }

          result = subject.send(
            :will_exceed_source_counts?,
            destination_id: 1,
            source_id: 2,
            counts: counts,
          )
          expect(result).to be true
        end

        it 'returns false when adding would not exceed max' do
          counts = {
            1 => 40,
            2 => 5,
          }

          result = subject.send(
            :will_exceed_source_counts?,
            destination_id: 1,
            source_id: 2,
            counts: counts,
          )
          expect(result).to be false
        end

        it 'handles missing counts' do
          counts = {
            1 => 40,
          }

          result = subject.send(
            :will_exceed_source_counts?,
            destination_id: 1,
            source_id: 2,
            counts: counts,
          )
          expect(result).to be false
        end
      end
    end
  end

  describe 'When matching is disabled' do
    before(:all) do
      GrdaWarehouse::Utility.clear!
      # Enable de-duplication (the default)
      @config = GrdaWarehouse::Config.first_or_create
      @config.invalidate_cache
      @config.update(enable_auto_deduplication: false)
    end

    it 'does not recognize an obvious match' do
      processor = GrdaWarehouse::Tasks::IdentifyDuplicates.new(run_post_processing: false)
      processor.run!
      aggregate_failures do
        expect(GrdaWarehouse::WarehouseClient.where(source_id: client_in_source.id).count).to eq(1)
        expect(GrdaWarehouse::WarehouseClient.find_by(source_id: client_in_source.id).destination_id).to be_present
        expect(GrdaWarehouse::WarehouseClient.find_by(source_id: client_in_source.id).destination_id).to_not eq(client_in_destination.id)
      end
    end

    describe 'obvious match processing with a split' do
      let!(:split) { create :grda_warehouse_client_split_history, split_from: client_in_source.id, split_into: client_in_destination.id }

      it 'does not return an obvious match if it was split' do
        processor = GrdaWarehouse::Tasks::IdentifyDuplicates.new(run_post_processing: false)
        processor.run!
        aggregate_failures do
          expect(GrdaWarehouse::WarehouseClient.where(source_id: client_in_source.id).count).to eq(1)
          expect(GrdaWarehouse::WarehouseClient.find_by(source_id: client_in_source.id).destination_id).to be_present
          expect(GrdaWarehouse::WarehouseClient.find_by(source_id: client_in_source.id).destination_id).to_not eq(client_in_destination.id)
        end
      end
    end

    describe 'find merge candidates' do
      let!(:client_two_in_source) { create :grda_warehouse_hud_client, data_source: source_data_source }
      let!(:warehouse_data_source) { create :destination_data_source }

      before(:each) do
        processor = GrdaWarehouse::Tasks::IdentifyDuplicates.new(run_post_processing: false)
        processor.run!
        processor.match_existing!
      end

      it 'does not merge client and client 2 into a single destination client' do
        expect(client_in_source.destination_client.id).to_not eq(client_two_in_source.destination_client.id)
        expect(GrdaWarehouse::Hud::Client.destination.count).to eq(3)
      end

      describe 'merge processing after a split' do
        it 'sees four destination clients after split' do
          expect { split_client }.to change(destination_scope, :count).from(3).to(4)
        end

        it 'does not re-merge the split clients' do
          GrdaWarehouse::Tasks::IdentifyDuplicates.new(run_post_processing: false).match_existing!

          expect { split_client }.to change(destination_scope, :count).from(3).to(4)
        end
      end
    end
  end

  def split_client
    destination_client = client_in_source.destination_client
    split_client_id = destination_client.source_clients.last.id
    destination_client.split(
      [split_client_id],
      nil,
      [],
      user,
    )
  end
end
