###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'json'
require 'stringio'
require 'tmpdir'
require 'rspec/core/sandbox'
require_relative '../../../lib/ci_rspec/file_timing_formatter'

# Runs a tiny RSpec world in-process, so this must not require rails_helper.
RSpec.describe CiRspec::FileTimingFormatter do
  # Spec files written below advance this clock instead of sleeping.
  let(:clock) do
    Class.new do
      attr_reader :now

      def initialize
        @now = 0.0
      end

      def advance(seconds)
        @now += seconds
      end
    end.new
  end

  let(:spec_dir) { Dir.mktmpdir('file_timing_formatter_spec') }

  before { stub_const('FileTimingFormatterSpecClock', clock) }
  after { FileUtils.remove_entry(spec_dir) }

  def write_spec(name, body)
    path = File.join(spec_dir, name)
    File.write(path, body)
    path
  end

  # Runs the given spec files in a sandboxed RSpec world and returns the parsed formatter output.
  def run_specs(files, extra_args: [])
    formatter_output = StringIO.new
    fake_clock = clock
    formatter_class = Class.new(described_class) do
      RSpec::Core::Formatters.register self, :example_group_started, :example_group_finished, :example_failed, :close
      define_method(:initialize) { |output| super(output, clock: -> { fake_clock.now }) }
    end

    # An empty options file keeps the project's .rspec (e.g. --require rails_helper) out of the sandbox.
    options_file = write_spec('empty_options', '')
    args = ['--options', options_file, *extra_args, *files]

    RSpec::Core::Sandbox.sandboxed do |config|
      config.add_formatter(formatter_class, formatter_output)
      RSpec::Core::Runner.run(args, StringIO.new, StringIO.new)
    end

    JSON.parse(formatter_output.string)
  end

  it 'records one entry per file, summing top-level describes and ignoring nested groups' do
    two_describes = write_spec('two_describes_spec.rb', <<~RUBY)
      RSpec.describe 'first' do
        it('a') { FileTimingFormatterSpecClock.advance(2) }

        describe 'nested' do
          it('b') { FileTimingFormatterSpecClock.advance(3) }
        end
      end

      RSpec.describe 'second' do
        before(:all) { FileTimingFormatterSpecClock.advance(1) }
        after(:all) { FileTimingFormatterSpecClock.advance(0.5) }

        it('c') { FileTimingFormatterSpecClock.advance(4) }
      end
    RUBY
    other = write_spec('other_spec.rb', <<~RUBY)
      RSpec.describe 'other' do
        it('d') { FileTimingFormatterSpecClock.advance(7) }
      end
    RUBY

    result = run_specs([two_describes, other])

    expect(result).to eq(
      'files' => {
        two_describes => 10.5,
        other => 7.0,
      },
    )
  end

  it 'still writes the file on abort and omits the file that was cut short' do
    finished = write_spec('a_finished_spec.rb', <<~RUBY)
      RSpec.describe 'finished' do
        it('a') { FileTimingFormatterSpecClock.advance(3) }
      end
    RUBY
    interrupted = write_spec('b_interrupted_spec.rb', <<~RUBY)
      RSpec.describe 'completed half' do
        it('b') { FileTimingFormatterSpecClock.advance(2) }
      end

      RSpec.describe 'failing half' do
        it('c') do
          FileTimingFormatterSpecClock.advance(1)
          raise 'boom'
        end
      end
    RUBY
    never_started = write_spec('c_never_started_spec.rb', <<~RUBY)
      RSpec.describe 'never started' do
        it('d') { FileTimingFormatterSpecClock.advance(5) }
      end
    RUBY

    result = run_specs([finished, interrupted, never_started], extra_args: ['--fail-fast'])

    expect(result).to eq('files' => { finished => 3.0 })
  end

  it 'omits files with a failure when the run is not aborted' do
    setup_fails = write_spec('a_setup_fails_spec.rb', <<~RUBY)
      RSpec.describe 'setup fails' do
        before(:all) { raise 'boom' }

        it('a') { FileTimingFormatterSpecClock.advance(100) }
      end
    RUBY
    nested_failure = write_spec('b_nested_failure_spec.rb', <<~RUBY)
      RSpec.describe 'has a nested failure' do
        describe 'nested' do
          it('b') { raise 'boom' }
        end
      end

      RSpec.describe 'passing half' do
        it('c') { FileTimingFormatterSpecClock.advance(2) }
      end
    RUBY
    passing = write_spec('c_passing_spec.rb', <<~RUBY)
      RSpec.describe 'passing' do
        it('d') { FileTimingFormatterSpecClock.advance(3) }
      end
    RUBY

    result = run_specs([setup_fails, nested_failure, passing])

    expect(result).to eq('files' => { passing => 3.0 })
  end

  it 'writes an empty file list when no group runs' do
    filtered = write_spec('filtered_spec.rb', <<~RUBY)
      RSpec.describe 'filtered', :skip_me do
        it('a') { FileTimingFormatterSpecClock.advance(3) }
      end
    RUBY

    result = run_specs([filtered], extra_args: ['--tag', '~skip_me'])

    expect(result).to eq('files' => {})
  end
end
