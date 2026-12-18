###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'json'
require 'open3'
require 'tempfile'

RSpec.describe 'bin/ci_matrix_router.rb' do
  let(:script_path) { File.expand_path('../../bin/ci_matrix_router.rb', __dir__) }
  let(:github_output) { Tempfile.new('github_output') }
  let(:env) do
    {
      'GITHUB_OUTPUT' => github_output.path,
      'COMMIT_MSG' => '',
      'EVENT_NAME' => 'push',
      'INPUT_TEST_PATH' => '',
      'INPUT_WITH_OKTA' => 'false',
      'INPUT_WITH_LOGGING' => 'false',
    }
  end

  after do
    github_output.unlink
  end

  def run_script(custom_env = {})
    full_env = env.merge(custom_env)
    stdout, stderr, status = Open3.capture3(full_env, "ruby #{script_path}")
    unless status.success?
      puts "STDOUT: #{stdout}"
      puts "STDERR: #{stderr}"
    end
    expect(status.success?).to be true
    parse_output
  end

  def parse_output
    File.read(github_output.path).split("\n").each_with_object({}) do |line, hash|
      key, value = line.split('=', 2)
      hash[key] = value
    end
  end

  context 'when it is a pull request' do
    it 'runs all categories by default' do
      output = run_script('EVENT_NAME' => 'pull_request')
      expect(output['run_hmis']).to eq 'true'
      expect(output['run_warehouse']).to eq 'true'
      expect(output['run_unit']).to eq 'true'
      expect(JSON.parse(output['unit_matrix'])['test_group']).not_to be_empty
    end
  end

  context 'when ci-focus is provided in commit message' do
    it 'routes to HMIS if path matches' do
      output = run_script('COMMIT_MSG' => 'debug [ci-focus: drivers/hmis/spec/system/hmis/my_spec.rb]')
      expect(output['run_hmis']).to eq 'true'
      expect(output['run_warehouse']).to eq 'false'
      expect(output['run_unit']).to eq 'false'
      expect(output['focused_path']).to eq 'drivers/hmis/spec/system/hmis/my_spec.rb'

      unit_matrix = JSON.parse(output['unit_matrix'])
      expect(unit_matrix['test_group']).to be_empty
    end

    it 'routes to Warehouse if path matches' do
      output = run_script('COMMIT_MSG' => 'debug [ci-focus: spec/system/rails/my_spec.rb]')
      expect(output['run_hmis']).to eq 'false'
      expect(output['run_warehouse']).to eq 'true'
      expect(output['run_unit']).to eq 'false'
      expect(output['focused_path']).to eq 'spec/system/rails/my_spec.rb'
    end

    it 'routes to unit tests for other paths' do
      output = run_script('COMMIT_MSG' => 'debug [ci-focus: spec/models/user_spec.rb]')
      expect(output['run_hmis']).to eq 'false'
      expect(output['run_warehouse']).to eq 'false'
      expect(output['run_unit']).to eq 'true'
      expect(output['focused_path']).to eq 'spec/models/user_spec.rb'

      unit_matrix = JSON.parse(output['unit_matrix'])
      expect(unit_matrix['test_group']).to eq([{ 'id' => 'focused', 'test_path' => 'spec/models/user_spec.rb' }])
    end
  end

  context 'when flags are provided' do
    it 'enables flags from commit message' do
      output = run_script('COMMIT_MSG' => 'test with-okta with-logging')
      expect(output['okta']).to eq 'true'
      expect(output['logging']).to eq 'true'
    end

    it 'enables flags from workflow input' do
      output = run_script(
        'INPUT_WITH_OKTA' => 'true',
        'INPUT_WITH_LOGGING' => 'true',
      )
      expect(output['okta']).to eq 'true'
      expect(output['logging']).to eq 'true'
    end

    # Per-file timings from every main run replaced profiling runs.
    it 'has no profiling output' do
      output = run_script('COMMIT_MSG' => 'test ci-profile')
      expect(output).not_to have_key('profiling')
    end
  end

  context 'when workflow input test_path is provided' do
    it 'takes precedence over commit message' do
      output = run_script(
        'INPUT_TEST_PATH' => 'spec/models/user_spec.rb',
        'COMMIT_MSG' => 'debug [ci-focus: spec/models/post_spec.rb]',
      )
      expect(output['focused_path']).to eq 'spec/models/user_spec.rb'
    end
  end

  context 'when no focus is provided' do
    # Ids must match the ci_bucket_N.txt files bin/ci_bucket_plan.rb writes. There is no catch-all
    # job: the plan assigns every spec file to exactly one bucket.
    it 'emits UNIT_BUCKET_COUNT bucket entries then ci_auth, with no ci_default' do
      output = run_script
      groups = JSON.parse(output['unit_matrix'])['test_group']
      bucket_count = output['bucket_count'].to_i

      expected_buckets = (1..bucket_count).map { |n| { 'id' => "ci_bucket_#{n}", 'bucket' => true } }
      expect(bucket_count).to eq 10
      expect(groups).to eq(expected_buckets + [{ 'id' => 'ci_auth', 'auth' => true }])
    end

    # A step whose `if: matrix.test_group.<flag>` is false is skipped, not failed, so dropping this
    # entry loses the arms' coverage on a green run — for `devise`, the whole AUTH_METHOD=devise arm.
    it 'adds a ci_auth entry carrying the once-per-run arm flag' do
      output = run_script
      groups = JSON.parse(output['unit_matrix'])['test_group']

      expect(groups.find { |g| g['id'] == 'ci_auth' }).to eq('id' => 'ci_auth', 'auth' => true)
    end

    # ci_auth runs the arms alone. Marking it a bucket would run a bucket's spec list on top of them;
    # buckets stay plain so the arms do not extend their wall clock.
    it 'keeps ci_auth out of the buckets and the arm flag off the buckets' do
      output = run_script
      groups = JSON.parse(output['unit_matrix'])['test_group']
      buckets = groups.select { |g| g['bucket'] }

      expect(groups.find { |g| g['id'] == 'ci_auth' }).not_to have_key('bucket')
      expect(buckets).to all(satisfy { |g| !g.key?('auth') })
    end

    # A focused run replaces the whole matrix with one entry, so the arms must not appear there.
    it 'omits ci_auth from a focused run' do
      output = run_script('COMMIT_MSG' => 'debug [ci-focus: spec/models/user_spec.rb]')
      groups = JSON.parse(output['unit_matrix'])['test_group']

      expect(groups.map { |g| g['id'] }).to eq ['focused']
    end
  end

  context 'when validating test paths' do
    it 'rejects paths with shell metacharacters' do
      output = run_script('COMMIT_MSG' => 'test [ci-focus: spec/models/user_spec.rb; rm -rf /]')
      expect(output['focused_path']).to eq ''
      expect(output['run_unit']).to eq 'true'
    end

    it 'accepts paths with safe characters including glob patterns and spaces' do
      output = run_script('COMMIT_MSG' => 'test [ci-focus: drivers/hmis/spec/system/*_spec.rb]')
      expect(output['focused_path']).to eq 'drivers/hmis/spec/system/*_spec.rb'

      output = run_script('COMMIT_MSG' => 'test [ci-focus: spec/models/user spec.rb]')
      expect(output['focused_path']).to eq 'spec/models/user spec.rb'
    end
  end

  context 'when fetching commit messages from git' do
    it 'handles pull_request events gracefully when HEAD^2 does not exist' do
      # Without COMMIT_MSG, it will try to fetch from git. Even if HEAD^2 doesn't exist,
      # the script should continue gracefully without appending empty strings
      output = run_script('EVENT_NAME' => 'pull_request')
      expect(output['run_unit']).to eq 'true'
    end
  end
end
