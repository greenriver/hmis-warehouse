###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

# frozen_string_literal: true

require_relative './table_comparisons'

RSpec.shared_context 'datalab testkit context', shared_context: :metadata do
  include DatalabTestkit::TableComparisons

  def shared_filter_spec
    {
      start: Date.parse('2023-10-01'),
      end: Date.parse('2024-09-30'),
      user_id: User.setup_system_user.id,
      coc_codes: ['XX-500', 'XX-501'],
    }.freeze
  end

  def default_filter
    ::Filters::HudFilterBase.new(shared_filter_spec)
  end

  def hmis_file_prefix
    'drivers/datalab_testkit/spec/fixtures/inputs/*'
  end

  def result_file_prefix
    'drivers/datalab_testkit/spec/fixtures/results/'
  end

  def result_file(name)
    File.join(result_file_prefix, name)
  end

  def setup(cleanup_enrollment_cocs: ENV['CLEANUP_ENROLLMENT_COCS'] == 'true')
    HmisCsvImporter::Utility.clear!
    GrdaWarehouse::Utility.clear!

    # Will use stored fixed point if one exists, instead of reprocessing the fixture, delete the pg_fixture to regenerate
    if fixpoints_exist?
      puts "Restoring Fixtures #{Time.current}"
      without_service_history_indexes { warehouse_fixture.restore }
      app_fixture.restore
      puts "Fixtures Restored #{Time.current}"
    else
      Dir.glob(hmis_file_prefix).select { |f| File.directory? f }.each do |file_path|
        # puts "*** #{file_path} ***"
        import_hmis_csv_fixture(file_path, run_jobs: false, skip_location_cleanup: true)
      end
      process_imported_fixtures(skip_location_cleanup: true)
      warehouse_fixture.store
      app_fixture.store
    end

    # Cleanup EnrollmentCoC to match production behavior where ProjectCleanup corrects mismatches
    # This matches what happens in the UI/production when skip_location_cleanup is false
    # Only run if explicitly requested via cleanup_enrollment_cocs: true
    cleanup_enrollment_cocs_for_tests if cleanup_enrollment_cocs
  end

  def cleanup
    GrdaWarehouse::Utility.clear!
  end

  def fixpoints_exist?
    warehouse_fixture.exists? && app_fixture.exists?
  end

  def warehouse_fixture
    PgFixtures.new(
      directory: 'drivers/datalab_testkit/spec/fixpoints',
      excluded_tables: default_excluded_tables,
      model: GrdaWarehouseBase,
    )
  end

  def app_fixture
    PgFixtures.new(
      directory: 'drivers/datalab_testkit/spec/fixpoints',
      excluded_tables: default_excluded_tables,
      model: ApplicationRecord,
    )
  end

  # The fixpoint is data-only, so COPY updates every index row by row. Most of the restore is the
  # ~13M service_history rows, whose tables carry 7-8 indexes each. Dropping those indexes for the
  # load and building them once afterward is much faster.
  #
  # Leaves alone indexes that back a constraint (primary keys, unique constraints) and partition
  # indexes attached to an index on the parent table; Postgres won't drop either on its own.
  def without_service_history_indexes
    connection = GrdaWarehouseBase.connection
    indexes = droppable_service_history_indexes(connection)
    # Track what was actually dropped so a failure partway through only rebuilds those
    dropped_indexes = []
    puts "Dropping #{indexes.size} service history indexes for restore #{Time.current}"
    indexes.each do |index|
      connection.execute("DROP INDEX #{index['index_name']}")
      dropped_indexes << index
    end
    yield
  ensure
    rebuild_service_history_indexes(connection, dropped_indexes) if dropped_indexes.present?
  end

  def rebuild_service_history_indexes(connection, indexes)
    puts "Rebuilding #{indexes.size} service history indexes #{Time.current}"
    connection.execute("SET maintenance_work_mem = '512MB'")
    begin
      indexes.each { |index| connection.execute(index['index_definition']) }
    ensure
      connection.execute('RESET maintenance_work_mem')
    end
    puts "Service history indexes rebuilt #{Time.current}"
  end

  def droppable_service_history_indexes(connection)
    query = <<~SQL
      SELECT
        pg_index.indexrelid::regclass::text AS index_name,
        pg_get_indexdef(pg_index.indexrelid) AS index_definition
      FROM pg_index
      JOIN pg_class AS indexed_table ON indexed_table.oid = pg_index.indrelid
      WHERE indexed_table.relkind = 'r'
        AND (
          indexed_table.oid = 'public.service_history_enrollments'::regclass
          OR indexed_table.oid IN (
            SELECT inhrelid FROM pg_inherits
            WHERE inhparent = 'public.service_history_services'::regclass
          )
        )
        AND NOT EXISTS (
          SELECT 1 FROM pg_constraint WHERE pg_constraint.conindid = pg_index.indexrelid
        )
        AND NOT EXISTS (
          SELECT 1 FROM pg_inherits WHERE pg_inherits.inhrelid = pg_index.indexrelid
        )
      ORDER BY index_name
    SQL
    connection.select_all(query).to_a
  end

  # Cleanup EnrollmentCoC to match single-CoC projects
  # This replicates the logic from GrdaWarehouse::Tasks::ProjectCleanup#fix_client_locations
  # which runs in production but is skipped in tests via skip_location_cleanup: true
  def cleanup_enrollment_cocs_for_tests
    GrdaWarehouse::Hud::Project.find_each do |project|
      next unless project.enrollments.exists?

      coc_codes = project.project_cocs.map(&:effective_coc_code).uniq.
        select { |code| HudHelper.util.valid_coc?(code) }

      next unless coc_codes.present?

      # If project has exactly one CoC, fix all enrollments to match
      if coc_codes.count == 1
        project.enrollments.where.not(EnrollmentCoC: coc_codes).
          update_all(EnrollmentCoC: coc_codes.first, source_hash: nil)
      end

      # For multi-CoC projects, clear invalid CoCs
      project.enrollments.where.not(EnrollmentCoC: coc_codes).
        update_all(EnrollmentCoC: nil, source_hash: nil)
    end
  end

  def report_result
    # NOTE: SPM runs subsequent DQ reports, but sets @report_result, so we'll use that if available
    @report_result || ::HudReports::ReportInstance.last
  end

  # Generates a validations hash in the following format:
  # {
  #   'APR FY2026': {
  #     'Q7a' => [
  #       # Internal sum (note question for total is also Q7a)
  #       { total: 'B10', source: { question: 'Q7a', expression: 'C2+C3+C4+C5' }},
  #       # Equality to constant
  #       { total: 'B10', source: { question: 'Q7b', expression: 0 }},
  #       # Cross table comparison
  #       { total: 'B10', source: { question: 'Q4', expression: 'B7' }},
  #     ],
  #   },
  # }
  def validations
    validation_source_file = 'drivers/datalab_testkit/spec/fixtures/internal_consistency_validations/tup_validations.csv'
    validations = {}
    return validations unless File.exist?(validation_source_file)

    CSV.foreach(validation_source_file, headers: true) do |row|
      validations[row['Report']] ||= {}
      validations[row['Report']][row['Filename'].gsub('.csv', '')] ||= []
      validations[row['Report']][row['Filename'].gsub('.csv', '')] << {
        total: row['Field to validate'],
        source: {
          # NOTE: this will be getting a new column soon
          question: row['Filename'].gsub('.csv', ''),
          expression: row['Values to check against'],
        },
      }
    end
    validations
  end
end

RSpec.configure do |rspec|
  rspec.include_context 'datalab testkit context', include_shared: true
end
