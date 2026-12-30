###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

# This file is copied to spec/ when you run 'rails generate rspec:install'
ENV['RAILS_ENV'] = 'test'
require File.expand_path('../config/environment', __dir__)
# Prevent database truncation if the environment is production
abort('The Rails environment is running in production mode!') if Rails.env.production?
require 'spec_helper'
require 'rspec/rails'
require 'deprecation_helper'
require './db/seed_maker'
# require 'simplecov'
# require 'simplecov-console'
# SimpleCov.formatter = SimpleCov::Formatter::MultiFormatter.new(
#   [
#     SimpleCov::Formatter::HTMLFormatter,
#     SimpleCov::Formatter::Console,
#   ],
# )
# SimpleCov.start 'rails'
# Disabling SimpleCov, it is too noisy
# SimpleCov.start
# SimpleCov.add_filter '/test/'

# Add additional requires below this line. Rails is not loaded until this point!

# Requires supporting ruby files with custom matchers and macros
Dir[Rails.root.join('spec/support/**/*.rb')].sort.each { |f| require f }

# Checks for pending migration and applies them before tests are run.
# If you are not using ActiveRecord, you can remove this line.
# ActiveRecord::Migration.maintain_test_schema!
# ActiveRecord::Migration.maintain_test_schema!
# These will eventually be replaced with similar when we move to Rails 6
# system 'RAILS_ENV=test bin/rake warehouse:db:migrate'
# system 'RAILS_ENV=test bin/rake health:db:migrate'
# system 'RAILS_ENV=test bin/rake reporting:db:migrate'

RSpec.configure do |config|
  ENV['NO_LSA_RDS'] = 'true'
  # If you're not using ActiveRecord, or you'd prefer not to run each of your
  # examples within a transaction, remove the following line or assign false
  # instead of true.
  config.use_transactional_fixtures = true

  # RSpec Rails can automatically mix in different behaviors to your tests
  # based on their file location, for example enabling you to call `get` and
  # `post` in specs under `spec/controllers`.
  #
  # You can disable this behavior by removing the line below, and instead
  # explicitly tag your specs with their type, e.g.:
  #
  #     RSpec.describe UsersController, :type => :controller do
  #       # ...
  #     end
  #
  # The different available types are documented in the features, such as in
  # https://relishapp.com/rspec/rspec-rails/docs
  config.infer_spec_type_from_file_location!

  # Filter lines from Rails gems in backtraces.
  config.filter_rails_from_backtrace!
  # arbitrary gems may also be filtered via:
  # config.filter_gems_from_backtrace("gem name")

  # Devise's test helpers are meaningless under AUTH_METHOD=jwt (no Devise mapping/Warden session) and
  # their #sign_in would otherwise shadow JwtAuthenticationHelper#sign_in in the request-spec ancestor
  # chain. Gate them off under jwt, mirroring the production AuthMethod seams — a no-op under devise.
  unless AuthMethod.jwt?
    config.include Devise::Test::ControllerHelpers, type: :controller
    config.include Devise::Test::IntegrationHelpers, type: :request
  end

  # :devise_only / :jwt_only tag examples that only make sense on one arm; rationale for a tag over
  # an `if:` condition in docs/features/warehouse/ci-test-bucketing.md and
  # spec/lib/auth_method_arm_tags_spec.rb.
  #
  # Both mechanisms are needed, because they cover different invocations. filter_run_excluding covers
  # bulk runs; the before hook covers `rspec path:line`, --example, and an explicit --tag, where
  # RSpec's location and tag filters take priority over exclusion filters and would otherwise run the
  # example against routes that are not mounted.
  if AuthMethod.jwt?
    config.filter_run_excluding(:devise_only)
    config.before(:each, :devise_only) do |example|
      raise "#{example.location} is tagged :devise_only; re-run it under AUTH_METHOD=devise."
    end
  else
    config.filter_run_excluding(:jwt_only)
    config.before(:each, :jwt_only) do |example|
      raise "#{example.location} is tagged :jwt_only; re-run it under AUTH_METHOD=jwt."
    end
  end

  config.include FactoryBot::Syntax::Methods
  config.include HmisCsvFixtures
  config.include AccessControlSetup
  config.include HudReportAccess
  config.include HeaderKeyedRows
  config.include PreloadCoverageHelpers
  config.include DelayedJobHelpers

  require_relative 'support/s3_utils'
  config.include S3Utils

  config.before(:suite) do
    # disable paper trail to improve test performance
    PaperTrail.enabled = false

    # disable rack attack unless we are testing it explicitly
    Rack::Attack.enabled = false

    GrdaWarehouse::Utility.clear!
    examples = RSpec.world.filtered_examples.values.flatten
    example_file_paths = examples.map { |e| e.metadata[:file_path] }.uniq

    # Check if any examples are from HUD report drivers
    hud_report_examples = example_file_paths.grep(/\/drivers\/(hud_path_report|hud_spm_report|hud_data_quality_report)\//).any?

    # Check if all examples explicitly exclude fixpoints via metadata
    # To exclude fixpoints, add `exclude_fixpoints: true` to your RSpec.describe block:
    #   RSpec.describe MyClass, type: :model, exclude_fixpoints: true do
    all_exclude_fixpoints = examples.all? { |e| e.metadata[:exclude_fixpoints] }

    # Load fixpoints if we're running tests that may need them
    if hud_report_examples && !all_exclude_fixpoints
      Dir.glob('{drivers,spec}/**/fixpoints/*.yml').each do |filename|
        FileUtils.rm(filename)
      end
      Dir.glob('{drivers,spec}/**/fixpoints/*.sql').each do |filename|
        # The 2024 test kit is HUGE, so we'll use the preprocessed version
        # This means when the test kit changes, we need to update both the CSVs and the SQL fixpoint
        # To rebuild, push a commit that contains `[gh:rebuild_fixpoints]` in the commit message.
        next if filename.include?('drivers/datalab_testkit/spec/fixpoints')

        FileUtils.rm(filename)
      end
      GrdaWarehouse::WarehouseReports::ReportDefinition.maintain_report_definitions
      # maintain_report_definitions reaches Config.get outside a test transaction, which
      # commits a default Config row for the whole run. Remove it so every example starts
      # with an empty Config table and the config factories don't inherit its values.
      GrdaWarehouse::Config.delete_all
      GrdaWarehouse::Config.invalidate_cache
    end

    # Load HMIS form definitions and system form instances if we're testing the HMIS system tests.
    # This is an overall performance improvement to our system test suite, since all system tests depend on these forms.
    if example_file_paths.grep(%r{/drivers/hmis/spec/system/hmis/}).any? # rubocop:disable Style/RegexpLiteral
      E2eSystemSuite.seed_hmis_json_forms! if ENV['ENABLE_HMIS_API'] == 'true' && ENV['RUN_SYSTEM_TESTS'] == 'true'
    end

    AccessGroup.maintain_system_groups
  end

  config.before(:all) do
    # Ensure we _always_ have all appropriate CoCs
    GrdaWarehouse::Lookups::CocCode.maintain!

    # Ensure we have all the cohort columns
    GrdaWarehouse::Cohorts::CohortColumn.maintain!
  end

  # Config.get caches the settings row in a class variable for 30 seconds. A row
  # changed inside a rolled-back example would otherwise leak into the next one.
  config.before(:each) { GrdaWarehouse::Config.invalidate_cache }

  # Give each example the fresh RequestStore a real request gets. Controller specs bypass
  # RequestStore::Middleware, so state written there (e.g. PaperTrail's before_action setting
  # PaperTrail.request.enabled = false) would otherwise leak into every later example.
  config.before(:each) { RequestStore.clear! }

  # User.system_user memoizes unless Rails.env.test?. An example that stubs Rails.env would
  # otherwise cache a user that is rolled back with the example. Each class has its own memo.
  config.before(:each) do
    [User, Hmis::User].each { |klass| klass.instance_variable_set(:@system_user, nil) }
  end

  # Specs change WebMock's global connection settings. Restore the suite default from spec_helper
  # so they don't leak into later specs.
  config.before(:each) { WebMock.allow_net_connect! }
end

# Drivers
Dir[Rails.root.join('drivers/*/spec/support/*.rb')].sort.each { |f| require f }

RSpec.configure do |config|
  FactoryBot.definition_file_paths += Dir['drivers/*/spec/factories']
  FactoryBot.reload

  Dir[Rails.root.join('drivers/*/spec')].each { |x| config.project_source_dirs << x }
  Dir[Rails.root.join('drivers/*/lib')].each { |x| config.project_source_dirs << x }
  Dir[Rails.root.join('drivers/*/app')].each { |x| config.project_source_dirs << x }
end

VCR.configure do |config|
  config.ignore_hosts('127.0.0.1', 'localhost', 's3', 's3.dev.test')
end

def cleanup_test_environment
  GrdaWarehouse::Utility.clear!
  User.delete_all
  FactoryBot.reload
end

def default_excluded_tables
  ['versions', 'spatial_ref_sys', 'homeless_summary_report_clients', 'homeless_summary_report_results', 'hmis_csv_importer_logs', 'hap_report_clients', 'simple_report_cells', 'simple_report_universe_members', 'whitelisted_projects_for_clients', 'hmis_csv_import_validations', 'uploads', 'hmis_csv_loader_logs', 'import_logs', 'delayed_jobs', 'translations', 'schema_migrations'] +
  HmisCsvImporter::Utility.loader_table_classes.map(&:table_name) +
  HmisCsvImporter::Utility.importer_table_classes.map(&:table_name)
end

def path_for_warehouse_sign_in
  new_user_session_path
end

def regex_for_warehouse_sign_in
  /#{Regexp.escape(new_user_session_path)}/
end

# Arm-aware analogue of LoginAndPermissionsSpecHelper#expect_unauthenticated_api_request for the
# warehouse redirect surface. The request must run inside the block: under JWT a tokenless request
# to an authenticated route raises Idp::UnauthenticatedRequestError (oauth2-proxy owns sign-in, so
# an untokened request reaching Rails was never proxied), rather than redirecting as Devise does.
def expect_unauthenticated_warehouse_request
  return expect { yield }.to raise_error(Idp::UnauthenticatedRequestError) if AuthMethod.jwt?

  yield
  expect(response).to redirect_to(regex_for_warehouse_sign_in)
end
