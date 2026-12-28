###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

# Creates client external IDs from a Client custom data element. See CreateClientExternalIdsFromCde.
#
# Usage, where namespaces is prefix=namespace pairs separated by semicolons:
#   rails 'driver:hmis:create_client_external_ids_from_cde[cded_key,aaa=legacy_a;bbb=legacy_b]'        # dry run (default)
#   rails 'driver:hmis:create_client_external_ids_from_cde[cded_key,aaa=legacy_a;bbb=legacy_b,false]'  # apply
desc 'Create client external IDs from a Client custom data element (dry_run defaults to true)'
task :create_client_external_ids_from_cde, [:cded_key, :namespaces, :dry_run] => [:environment] do |_task, args|
  raise 'cded_key is required' if args[:cded_key].blank?

  dry_run = args[:dry_run].nil? || args[:dry_run].to_s == 'true'
  raise 'dry_run must be true or false' unless args[:dry_run].nil? || args[:dry_run].to_s.in?(['true', 'false'])

  namespaces = CreateClientExternalIdsFromCde.parse_namespaces(args[:namespaces])
  CreateClientExternalIdsFromCde.new(cded_key: args[:cded_key], namespaces: namespaces, dry_run: dry_run).run!
end

# Creates one external ID per value of a Client-owned custom data element. The prefix of each
# element's CustomDataElementID (the text before "--") selects the namespace, which must have
# an HmisExternalApis::ExternalIdType in the data source.
#
# Skips and reports:
# - blank or non-numeric values
# - elements whose prefix has no namespace
# - values equal to the client's own SSN, ignoring leading zeros if the SSN without them has at least 7 digits
# - values that already belong to another client in the namespace, or that appear on more than
#   one client in the source data
# - clients deleted while the task runs
# A client deleted after its row is inserted but before the commit has the row removed and reported;
# a re-run loads the value for the merged client. Run while no client merges are in progress.
# Values the client already has in the namespace are left alone, so re-running is a no-op.
# Source custom data elements are not modified.
#
# Rows are inserted with insert_all!, so no PaperTrail versions are written. Output, errors and
# the returned Summary identify rows by record ID and never include a value.
#
# Expects a single HMIS data source.
#
# Usage from a console (after `Rails.application.load_tasks`):
#   CreateClientExternalIdsFromCde.new(cded_key: 'some_cded_key', namespaces: { 'aaa' => 'legacy_a' }).run!
class CreateClientExternalIdsFromCde
  INSERT_BATCH_SIZE = 5_000
  PREFIX_SEPARATOR = '--'
  # Max skipped rows printed per reason; full lists are on the returned Summary.
  REPORT_LIMIT = 50

  class InsertFailed < StandardError; end

  Row = Data.define(:custom_data_element_id, :client_id, :namespace, :value)
  Skipped = Data.define(:custom_data_element_id, :client_id)
  Summary = Data.define(:candidates, :created, :already_present, :repeated, :invalid, :unknown_prefix, :matches_ssn, :collisions, :client_deleted, :dry_run)

  # @param argument [String] prefix=namespace pairs separated by semicolons
  # @return [Hash{String => String}]
  def self.parse_namespaces(argument)
    pairs = argument.to_s.split(';').map { |entry| entry.split('=', -1).map(&:strip) }
    valid = pairs.any? && pairs.all? { |pair| pair.size == 2 && pair.all?(&:present?) } && pairs.map(&:first).uniq.size == pairs.size
    raise ArgumentError, 'namespaces must be prefix=namespace pairs separated by semicolons, with each prefix once' unless valid

    pairs.to_h
  end

  def initialize(cded_key:, namespaces:, dry_run: true, batch_size: INSERT_BATCH_SIZE)
    @cded_key = cded_key
    @namespaces = namespaces
    @dry_run = dry_run
    @batch_size = batch_size
  end

  def run!
    data_source = GrdaWarehouse::DataSource.hmis.sole
    check_namespaces!(data_source)
    cded = Hmis::Hud::CustomDataElementDefinition.find_by!(
      key: @cded_key,
      owner_type: Hmis::Hud::Client.sti_name,
      data_source: data_source,
    )
    raise ArgumentError, "custom data element definition #{cded.id} must have field type string" unless cded.field_type == 'string'

    # One transaction, so the values are read and inserted together and a failure in this step writes nothing
    summary, inserted_ids, to_create = HmisExternalApis::ExternalId.transaction { migrate(cded, data_source) }
    # A statement inside the transaction can't see a delete that commits after its last check
    unless inserted_ids.empty?
      # Printed first, so the rows can be found if the cleanup fails
      puts "Committed #{inserted_ids.size} external IDs with created_at #{@inserted_at.utc.iso8601(6)}. Checking for clients deleted during the run. " \
           'If this step fails, remove the rows with that created_at whose client is deleted, then re-run.'
      summary = remove_rows_for_deleted_clients(summary, inserted_ids, to_create, data_source)
    end
    report(cded, summary)
    summary
  end

  private

  def check_namespaces!(data_source)
    configured = HmisExternalApis::ExternalIdType.where(data_source_id: data_source.id).pluck(:namespace)
    missing = @namespaces.values - configured
    raise ArgumentError, "namespaces not configured for data source #{data_source.id}: #{missing.join(', ')}" if missing.any?
  end

  def migrate(cded, data_source)
    elements = cde_elements(cded, data_source)
    unknown_prefix, known = elements.partition { |row| row.namespace.nil? }
    invalid, valid = known.partition { |row| row.value.blank? || !row.value.match?(/\A\d+\z/) }

    ssns = Hmis::Hud::Client.where(id: valid.map(&:client_id).uniq).pluck(:id, :SSN).to_h
    matches_ssn, rest = valid.partition { |row| own_ssn?(ssns[row.client_id], row.value) }

    existing_owner = existing_owners(valid)
    source_owners = valid.group_by { |row| [row.namespace, row.value] }.transform_values { |group| group.map(&:client_id).uniq }
    collisions, ok = rest.partition do |row|
      key = [row.namespace, row.value]
      source_owners[key].size > 1 || existing_owner.fetch(key, row.client_id) != row.client_id
    end
    already_present, to_create = ok.partition { |row| existing_owner.key?([row.namespace, row.value]) }
    # A client can repeat the same value across CDE rows; create it once.
    unique = to_create.uniq { |row| [row.namespace, row.value] }
    repeated = to_create.size - unique.size

    created, client_deleted, inserted_ids = insert!(unique, data_source)

    summary = Summary.new(
      candidates: elements.size,
      created: created,
      already_present: already_present.size,
      repeated: repeated,
      invalid: skipped(invalid),
      unknown_prefix: skipped(unknown_prefix),
      matches_ssn: skipped(matches_ssn),
      collisions: skipped(collisions),
      client_deleted: skipped(client_deleted),
      dry_run: @dry_run,
    )
    [summary, inserted_ids, unique]
  end

  # A valid SSN doesn't start with 000, so one that lost its leading zeros keeps at least 7 digits.
  # Smaller numbers, such as a masked XXXXX0042 or a zero-padded 000000042, are only compared exactly.
  def own_ssn?(ssn, value)
    digits = ssn.to_s.gsub(/\D/, '')
    digits == value || (digits.to_i >= 1_000_000 && digits.to_i == value.to_i)
  end

  # Removes rows inserted by this run whose client is no longer active. Like the inserts, this writes no
  # PaperTrail versions. The queries hold record IDs only, so database errors can't quote a value.
  #
  # @param rows [Array<Row>] rows sent to insert!, unique by [namespace, value]
  # @return [Summary]
  def remove_rows_for_deleted_clients(summary, inserted_ids, rows, data_source)
    stale = HmisExternalApis::ExternalId.
      for_clients.
      where(id: inserted_ids).
      where.not(source_id: Hmis::Hud::Client.where(data_source: data_source).select(:id))
    found = stale.pluck(:id, :namespace, :value)
    return summary if found.empty?

    stale.where(id: found.map(&:first)).delete_all
    keys = found.map { |_, namespace, value| [namespace, value] }.to_set
    removed = rows.select { |row| keys.include?([row.namespace, row.value]) }
    summary.with(created: summary.created - removed.size, client_deleted: summary.client_deleted + skipped(removed))
  end

  def cde_elements(cded, data_source)
    Hmis::Hud::CustomDataElement.
      where(data_element_definition: cded, owner_type: Hmis::Hud::Client.sti_name).
      where(owner_id: Hmis::Hud::Client.where(data_source: data_source).select(:id)).
      order(:id).
      pluck(:id, :owner_id, :CustomDataElementID, :value_string).
      map do |id, client_id, element_key, value|
        prefix, separator, = element_key.to_s.partition(PREFIX_SEPARATOR)
        namespace = separator.empty? ? nil : @namespaces[prefix]
        Row.new(custom_data_element_id: id, client_id: client_id, namespace: namespace, value: value&.strip)
      end
  end

  # @return [Hash{Array(String, String) => Integer}] client ID by [namespace, value]
  def existing_owners(rows)
    HmisExternalApis::ExternalId.
      for_clients.
      where(namespace: @namespaces.values, value: rows.map(&:value).uniq).
      pluck(:namespace, :value, :source_id).
      to_h { |namespace, value, client_id| [[namespace, value], client_id] }
  end

  # @return [Array(Integer, Array<Row>, Array<Integer>)] number of rows created, rows whose client was
  #   deleted, and IDs of the inserted external IDs
  def insert!(rows, data_source)
    return [rows.size, [], []] if @dry_run

    inserted_ids = []
    client_deleted = []
    @inserted_at = Time.current
    rows.each_slice(@batch_size) do |slice|
      active_ids = Hmis::Hud::Client.where(data_source: data_source, id: slice.map(&:client_id)).pluck(:id).to_set
      active, deleted = slice.partition { |row| active_ids.include?(row.client_id) }
      client_deleted += deleted
      next if active.empty?

      result = HmisExternalApis::ExternalId.insert_all!(
        active.map do |row|
          { source_type: Hmis::Hud::Client.sti_name, source_id: row.client_id, namespace: row.namespace, value: row.value, created_at: @inserted_at, updated_at: @inserted_at }
        end,
        returning: :id,
      )
      inserted_ids.concat(result.rows.map(&:first))
    end
    [inserted_ids.size, client_deleted, inserted_ids]
  rescue ActiveRecord::StatementInvalid => e
    # The database error quotes the SQL and the conflicting value, so it is not kept as the cause
    raise InsertFailed, "#{e.class.name} with #{rows.size} rows to insert; nothing was written", cause: nil
  end

  def skipped(rows)
    rows.map { |row| Skipped.new(custom_data_element_id: row.custom_data_element_id, client_id: row.client_id) }
  end

  def prefix
    @dry_run ? '[DRY RUN] ' : ''
  end

  def report(cded, summary)
    reasons = {
      'Invalid' => summary.invalid,
      'Unknown prefix' => summary.unknown_prefix,
      'Matches SSN' => summary.matches_ssn,
      'Collision' => summary.collisions,
      'Client deleted' => summary.client_deleted,
    }
    verb = @dry_run ? 'would create' : 'created'
    counts = reasons.map { |label, rows| "#{rows.size} #{label.downcase}" }.join(', ')
    puts "#{prefix}#{cded.key} (CDED #{cded.id}): #{summary.candidates} values, #{verb} #{summary.created} external IDs, " \
         "#{summary.already_present} already present, #{summary.repeated} repeated, #{counts}"
    reasons.each { |label, rows| report_skipped(label, rows) }
  end

  def report_skipped(label, rows)
    rows.first(REPORT_LIMIT).each do |row|
      puts "#{prefix}#{label}: CDE #{row.custom_data_element_id}, client #{row.client_id}"
    end
    puts "#{prefix}... and #{rows.size - REPORT_LIMIT} more #{label.downcase} rows" if rows.size > REPORT_LIMIT
  end
end
