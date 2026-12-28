###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'rails_helper'
require 'rake'
require_relative '../support/sentry_capture'

# The class is defined in the rake file, which Zeitwerk doesn't autoload. Load it once here;
# re-loading per example would redefine its constants.
load Rails.root.join('drivers/hmis/lib/tasks/create_client_external_ids_from_cde.rake')

RSpec.describe CreateClientExternalIdsFromCde do
  let!(:data_source) { create(:hmis_primary_data_source) }
  let!(:cded) do
    create(:hmis_custom_data_element_definition, data_source: data_source, owner_type: 'Hmis::Hud::Client', key: 'legacy_client_id', repeats: true)
  end
  let!(:client) { create(:hmis_hud_client, data_source: data_source) }
  let!(:other_client) { create(:hmis_hud_client, data_source: data_source) }
  let(:namespaces) { { 'aaa' => 'legacy_a', 'bbb' => 'legacy_b' } }

  before do
    create(:external_id_type, data_source: data_source, namespace: 'legacy_a')
    create(:external_id_type, data_source: data_source, namespace: 'legacy_b')
  end

  def add_value(client, value, prefix: 'aaa')
    create(
      :hmis_custom_data_element,
      data_source: data_source,
      data_element_definition: cded,
      owner: client,
      value_string: value,
      CustomDataElementID: "#{prefix}--#{SecureRandom.hex(8)}",
    )
  end

  def migration(dry_run: false, **options)
    described_class.new(cded_key: cded.key, namespaces: namespaces, dry_run: dry_run, **options)
  end

  # Runs without letting the report reach the spec output
  def run!(**options)
    summary = nil
    expect { summary = migration(**options).run! }.to output.to_stdout
    summary
  end

  def rows
    HmisExternalApis::ExternalId.pluck(:source_id, :namespace, :value)
  end

  def skipped_ids(list)
    list.map(&:custom_data_element_id)
  end

  # Runs action once, right after the first statement starting with sql_prefix, while run is in progress
  def after_first_insert(action, sql_prefix: 'INSERT INTO "external_ids"', &run)
    subscriber = lambda do |*, payload|
      next unless action && payload[:sql].start_with?(sql_prefix)

      current = action
      action = nil
      current.call
    end
    ActiveSupport::Notifications.subscribed(subscriber, 'sql.active_record', &run)
  end

  it 'creates one unpadded row in the namespace of each element prefix' do
    add_value(client, '48481', prefix: 'aaa')
    add_value(other_client, ' 48481 ', prefix: 'bbb')

    summary = run!

    expect(rows).to contain_exactly([client.id, 'legacy_a', '48481'], [other_client.id, 'legacy_b', '48481'])
    expect(summary.created).to eq(2)
  end

  it 'creates a row for each distinct value on one client' do
    add_value(client, '1')
    add_value(client, '2')
    add_value(client, '2')

    summary = run!

    expect(rows).to contain_exactly([client.id, 'legacy_a', '1'], [client.id, 'legacy_a', '2'])
    expect(summary.created).to eq(2)
  end

  it 'defaults to a dry run that prints the counts, lists skipped rows up to the limit and writes none' do
    stub_const("#{described_class}::REPORT_LIMIT", 1)
    add_value(client, '48481')
    listed = add_value(client, 'abc')
    unlisted = add_value(client, 'def')
    summary = nil

    expect do
      summary = described_class.new(cded_key: cded.key, namespaces: namespaces).run!
    end.to output(
      satisfy do |printed|
        printed.match?(/\[DRY RUN\].*3 values, would create 1 .* 2 invalid,/) &&
          printed.include?("[DRY RUN] Invalid: CDE #{listed.id},") &&
          !printed.include?("CDE #{unlisted.id},") &&
          printed.include?('[DRY RUN] ... and 1 more invalid rows')
      end,
    ).to_stdout

    expect(summary.to_h).to include(created: 1, dry_run: true)
    expect(rows).to eq([])
  end

  it 'creates nothing on a second run and counts the values as already present' do
    add_value(client, '48481')
    run!

    summary = nil
    expect { summary = run! }.not_to(change { rows })

    expect(summary.to_h).to include(created: 0, already_present: 1, collisions: [])
  end

  it 'skips and lists unusable values while loading the rest' do
    valid = add_value(client, '111')
    blank = add_value(client, ' ')
    alpha = add_value(client, 'abc12')
    unknown = add_value(client, '222', prefix: 'zzz')
    shared = [add_value(client, '333'), add_value(other_client, '333')]

    summary = run!

    expect(rows).to eq([[client.id, 'legacy_a', valid.value_string]])
    expect(skipped_ids(summary.invalid)).to contain_exactly(blank.id, alpha.id)
    expect(skipped_ids(summary.unknown_prefix)).to contain_exactly(unknown.id)
    expect(skipped_ids(summary.collisions)).to match_array(shared.map(&:id))
  end

  it 'skips a value another client already holds in the namespace' do
    create(:legacy_external_id, source: other_client, value: '333')
    element = add_value(client, '333')

    summary = run!

    expect(rows).to eq([[other_client.id, 'legacy_a', '333']])
    expect(skipped_ids(summary.collisions)).to eq([element.id])
  end

  it 'ignores elements on deleted clients and leaves the source elements unchanged' do
    element = add_value(client, ' 42 ')
    on_deleted_client = add_value(other_client, '42')
    other_client.update_column(:DateDeleted, Time.current)
    expect(Hmis::Hud::CustomDataElement.where(id: on_deleted_client.id)).to exist
    summary = nil

    expect { summary = run! }.not_to(change { element.reload.attributes })

    expect(rows).to eq([[client.id, 'legacy_a', '42']])
    expect(summary.to_h).to include(candidates: 1, collisions: [])
  end

  it 'counts every element exactly once' do
    client.update!(SSN: '900112222')
    create(:legacy_external_id, source: client, value: '2')
    ['1', '1', '2', ' ', '900112222'].each { |value| add_value(client, value) }
    add_value(client, '4', prefix: 'zzz')
    add_value(client, '333')
    add_value(other_client, '333')
    summary = nil

    expect { summary = migration.run! }.to output(/ 1 repeated,/).to_stdout

    counts = summary.to_h.except(:candidates, :dry_run).transform_values { |value| value.is_a?(Array) ? value.size : value }
    expect(counts).to eq(created: 1, already_present: 1, repeated: 1, invalid: 1, unknown_prefix: 1, matches_ssn: 1, collisions: 2, client_deleted: 0)
    expect(summary.candidates).to eq(counts.values.sum)
  end

  it 'raises before writing when a namespace is not configured for the data source' do
    add_value(client, '48481')
    other_data_source = create(:hmis_data_source)
    create(:external_id_type, data_source: other_data_source, namespace: 'legacy_c')
    # The task expects a single HMIS data source
    other_data_source.destroy!
    migration = described_class.new(cded_key: cded.key, namespaces: { 'aaa' => 'legacy_a', 'bbb' => 'legacy_c' }, dry_run: false)

    expect { migration.run! }.to raise_error(ArgumentError, /not configured.*legacy_c/)
    expect(rows).to eq([])
  end

  it 'prints element IDs for skipped rows without their values' do
    alpha = add_value(client, 'abc90909090')
    shared = [add_value(client, '80808080808'), add_value(other_client, '80808080808')]

    expect { migration.run! }.to output(
      satisfy do |printed|
        [alpha, *shared].all? { |element| printed.include?("CDE #{element.id},") } &&
          !printed.include?('abc90909090') && !printed.include?('80808080808')
      end,
    ).to_stdout
  end

  it "skips a value equal to the digits of the client's own SSN without printing it" do
    client.update_column(:SSN, '900-11-2222')
    element = add_value(client, '900112222')
    summary = nil

    expect { summary = migration.run! }.to output(satisfy { |printed| !printed.include?('900112222') }).to_stdout

    expect(skipped_ids(summary.matches_ssn)).to eq([element.id])
    expect(rows).to eq([])
  end

  it "skips and reports a value equal to the client's SSN without its leading zero" do
    client.update_column(:SSN, '012345678')
    element = add_value(client, '12345678')
    summary = nil

    expect { summary = migration.run! }.to output(/Matches SSN: CDE #{element.id},/).to_stdout

    expect(skipped_ids(summary.matches_ssn)).to eq([element.id])
    expect(rows).to eq([])
  end

  it 'ignores leading zeros only for an SSN with at least 7 digits' do
    client.update_column(:SSN, '1234567')
    other_client.update_column(:SSN, '123456')
    skipped = add_value(client, '001234567')
    add_value(other_client, '00123456')

    summary = run!

    expect(skipped_ids(summary.matches_ssn)).to eq([skipped.id])
    expect(rows).to eq([[other_client.id, 'legacy_a', '00123456']])
  end

  it 'loads a short value that equals a zero-padded SSN without its leading zeros' do
    client.update_column(:SSN, '000000042')
    add_value(client, '42')

    summary = run!

    expect(rows).to eq([[client.id, 'legacy_a', '42']])
    expect(summary.matches_ssn).to eq([])
  end

  it 'compares a masked SSN only on its exact digits' do
    client.update_column(:SSN, 'XXXXX0042')
    add_value(client, '42')
    exact = add_value(client, '0042')

    summary = run!

    expect(rows).to eq([[client.id, 'legacy_a', '42']])
    expect(skipped_ids(summary.matches_ssn)).to eq([exact.id])
  end

  it 'raises before writing when the custom data element definition is not a string' do
    add_value(client, '48481')
    cded.update_column(:field_type, 'integer')

    expect { migration.run! }.to raise_error(ArgumentError, /field type string/)
    expect(rows).to eq([])
  end

  it "skips another client's element holding a client's SSN" do
    client.update!(SSN: '900112222')
    own = add_value(client, '900112222')
    other = add_value(other_client, '900112222')

    summary = run!

    expect(rows).to eq([])
    expect(skipped_ids(summary.matches_ssn)).to eq([own.id])
    expect(skipped_ids(summary.collisions)).to eq([other.id])
  end

  it 'returns skipped rows that do not carry values' do
    add_value(client, 'abc90909090')

    expect(run!.inspect).not_to include('abc90909090')
  end

  it 'writes nothing and raises counts only when an insert hits a unique index' do
    add_value(client, '70707070707')
    add_value(client, '60606060606')
    third_client = create(:hmis_hud_client, data_source: data_source)
    conflict = -> { create(:legacy_external_id, source: third_client, value: '60606060606') }

    expect { after_first_insert(conflict) { migration(batch_size: 1).run! } }.to raise_error(described_class::InsertFailed) do |error|
      expect(error.message).to include('2 rows to insert')
      expect(error.message).not_to match(/70707070707|60606060606/)
      expect(error.cause).to be_nil
    end
    expect(rows).to eq([])
  end

  it 'creates no row for a client deleted after the values are read, and reports it' do
    add_value(client, '1')
    element = add_value(other_client, '2')
    deletion = -> { other_client.update_column(:DateDeleted, Time.current) }

    summary = after_first_insert(deletion) { run!(batch_size: 1) }

    expect(rows).to eq([[client.id, 'legacy_a', '1']])
    expect(summary.created).to eq(1)
    expect(skipped_ids(summary.client_deleted)).to eq([element.id])
  end

  it 'removes the row of a client merged before the commit, so a re-run loads it for the retained client' do
    element = add_value(client, '1')
    # What a merge does to the client and its element
    merge = lambda do
      client.update_column(:DateDeleted, Time.current)
      element.update_column(:owner_id, other_client.id)
    end

    # The task's transaction is a savepoint inside the example's transaction
    summary = after_first_insert(merge, sql_prefix: 'RELEASE SAVEPOINT') { run! }

    expect(rows).to eq([])
    expect(summary.created).to eq(0)
    expect(skipped_ids(summary.client_deleted)).to eq([element.id])

    run!
    expect(rows).to eq([[other_client.id, 'legacy_a', '1']])
  end

  it 'keeps a row it did not insert on a deleted client' do
    create(:legacy_external_id, source: other_client, value: '999')
    other_client.update_column(:DateDeleted, Time.current)
    add_value(client, '1')

    run!

    expect(rows).to contain_exactly([other_client.id, 'legacy_a', '999'], [client.id, 'legacy_a', '1'])
  end

  it 'prints how to find the committed rows when the cleanup fails' do
    add_value(client, '70707070707')
    fail_cleanup = -> { allow(HmisExternalApis::ExternalId).to receive(:for_clients).and_raise(ActiveRecord::ConnectionNotEstablished) }

    expect do
      expect { after_first_insert(fail_cleanup, sql_prefix: 'RELEASE SAVEPOINT') { migration.run! } }.
        to raise_error(ActiveRecord::ConnectionNotEstablished)
    end.to output(
      satisfy do |printed|
        created_at = HmisExternalApis::ExternalId.sole.created_at.utc.iso8601(6)
        printed.include?("Committed 1 external IDs with created_at #{created_at}") && !printed.include?('70707070707')
      end,
    ).to_stdout
  end

  describe 'error reports' do
    include_context 'sentry capture'

    let(:first_value) { SecureRandom.random_number(10**10...10**11).to_s }
    let(:second_value) { SecureRandom.random_number(10**10...10**11).to_s }

    before do
      add_value(client, first_value)
      add_value(client, second_value)
      # Leave only what the run itself records
      Sentry.get_current_scope.clear_breadcrumbs
    end

    # Reports a task error the way `rails <task>` does
    def report_as_rake(error)
      expect { Rake::Application.new.display_error_message(error) }.to output.to_stderr
    end

    it 'reports an insert conflict without ID values' do
      third_client = create(:hmis_hud_client, data_source: data_source)
      conflict = -> { create(:legacy_external_id, source: third_client, value: second_value) }
      Sentry.get_current_scope.clear_breadcrumbs

      expect { after_first_insert(conflict) { migration(batch_size: 1).run! } }.
        to raise_error(described_class::InsertFailed) { |error| report_as_rake(error) }

      expect(sentry_events.size).to eq(1)
      expect(sentry_payload).to include('InsertFailed')
      expect(sentry_payload).not_to include(first_value)
      expect(sentry_payload).not_to include(second_value)
    end

    it 'reports a cleanup failure without ID values' do
      fail_cleanup = -> { allow(HmisExternalApis::ExternalId).to receive(:for_clients).and_raise(ActiveRecord::ConnectionNotEstablished) }

      expect do
        expect { after_first_insert(fail_cleanup, sql_prefix: 'RELEASE SAVEPOINT') { migration.run! } }.
          to raise_error(ActiveRecord::ConnectionNotEstablished) { |error| report_as_rake(error) }
      end.to output.to_stdout

      expect(sentry_events.size).to eq(1)
      expect(sentry_payload).to include('ConnectionNotEstablished')
      expect(sentry_payload).not_to include(first_value)
      expect(sentry_payload).not_to include(second_value)
    end
  end

  describe '.parse_namespaces' do
    it 'maps each prefix to its namespace' do
      expect(described_class.parse_namespaces('aaa=legacy_a;bbb=legacy_b')).to eq(namespaces)
    end

    it 'raises on a missing, incomplete or repeated entry' do
      [nil, '', 'aaa', 'aaa=', '=legacy_a', 'aaa=legacy_a=x', 'aaa=legacy_a;aaa=legacy_b'].each do |argument|
        expect { described_class.parse_namespaces(argument) }.to raise_error(ArgumentError, /namespaces/), argument.inspect
      end
    end
  end
end

RSpec.describe 'create_client_external_ids_from_cde rake task', type: :task do
  let(:task_name) { 'create_client_external_ids_from_cde' }
  let(:migration) { instance_double(CreateClientExternalIdsFromCde, run!: nil) }

  before do
    Rake::Task.clear
    Rake.application = Rake::Application.new
    # Other rake specs clear the task list, so redefine the task; silence the constant redefinition warnings.
    silence_warnings { load Rails.root.join('drivers/hmis/lib/tasks/create_client_external_ids_from_cde.rake') }
    Rake::Task.define_task(:environment)
    allow(CreateClientExternalIdsFromCde).to receive(:new).and_return(migration)
  end

  def run_task(*args)
    Rake::Task[task_name].reenable
    Rake::Task[task_name].invoke(*args)
  end

  it 'passes the parsed namespaces and defaults to a dry run' do
    run_task('legacy_client_id', 'aaa=legacy_a')

    expect(CreateClientExternalIdsFromCde).to have_received(:new).with(cded_key: 'legacy_client_id', namespaces: { 'aaa' => 'legacy_a' }, dry_run: true)
    expect(migration).to have_received(:run!)
  end

  it 'applies when dry_run is false' do
    run_task('legacy_client_id', 'aaa=legacy_a', 'false')

    expect(CreateClientExternalIdsFromCde).to have_received(:new).with(cded_key: 'legacy_client_id', namespaces: { 'aaa' => 'legacy_a' }, dry_run: false)
    expect(migration).to have_received(:run!)
  end

  it 'rejects a blank cded_key, a malformed namespaces argument or a bad dry_run value' do
    expect { run_task(' ', 'aaa=legacy_a') }.to raise_error(/cded_key is required/)
    expect { run_task('legacy_client_id', 'aaa') }.to raise_error(ArgumentError, /namespaces/)
    expect { run_task('legacy_client_id', 'aaa=legacy_a', 'yes') }.to raise_error(/dry_run must be true or false/)
    expect(CreateClientExternalIdsFromCde).not_to have_received(:new)
  end
end
