###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'json'
require 'rspec/core'

module CiRspec
  # Records wall time per spec file for CI bucket packing (bin/ci_bucket_plan.rb).
  #
  #   rspec --require ./lib/ci_rspec/file_timing_formatter \
  #     --format CiRspec::FileTimingFormatter --out tmp/ci_timings/$CI_BUCKET_ID.json
  #
  # Only top-level groups are timed, so the time includes before(:all)/after(:all). Times are
  # summed per file, so a file with several top-level describes reports its full cost.
  #
  # On close it writes `{ "files": { "./path_spec.rb": 41.2 } }`, including after an abort. A top-level
  # group that finishes while RSpec wants to quit (--fail-fast, SIGINT, load errors) was cut short,
  # so its whole file is dropped, including time summed from the file's earlier describes. A file with a
  # failed example is dropped too: a failure skips work (a before(:all) error skips the whole group), so
  # its time would make a slow file look fast.
  #
  # If the run didn't abort and nothing failed, every file RSpec loaded with no recorded time is
  # written as 0.0. Files whose top-level groups are all filtered out (e.g. :devise_only under the jwt
  # arm) never start a group, and would otherwise stay unknown to the packer forever.
  #
  # Plain Ruby: no Rails dependency.
  class FileTimingFormatter
    RSpec::Core::Formatters.register self, :example_group_started, :example_group_finished, :example_failed, :close

    MONOTONIC_CLOCK = -> { Process.clock_gettime(Process::CLOCK_MONOTONIC) }

    attr_reader :output

    def initialize(output, clock: MONOTONIC_CLOCK)
      @output = output
      @clock = clock
      @started_at = {}
      @seconds_by_file = Hash.new(0.0)
      # Files cut short by an abort or a failure.
      @aborted_files = {}
    end

    def example_group_started(notification)
      group = notification.group
      return unless group.top_level?

      @started_at[group] = @clock.call
    end

    def example_group_finished(notification)
      group = notification.group
      return unless group.top_level?

      started_at = @started_at.delete(group)
      return if started_at.nil?

      path = group.metadata[:rerun_file_path]
      if RSpec.world.wants_to_quit
        @aborted_files[path] = true
        return
      end

      @seconds_by_file[path] += @clock.call - started_at
    end

    # Also fires for every example skipped by a before(:all) error.
    def example_failed(notification)
      top_level_group = notification.example.example_group.parent_groups.last
      @aborted_files[top_level_group.metadata[:rerun_file_path]] = true
    end

    def close(_notification)
      completed = @seconds_by_file.reject { |path, _| @aborted_files.key?(path) }
      completed = zero_filled(completed) unless aborted?
      rounded = completed.sort.to_h { |path, seconds| [path, seconds.round(3)] }

      output.write(JSON.generate({ files: rounded }))
      output.write("\n")
    end

    private

    def aborted?
      RSpec.world.wants_to_quit || @aborted_files.any?
    end

    # Normalized the way RSpec builds rerun_file_path, so loaded files match the timed keys.
    def zero_filled(seconds_by_file)
      loaded_files = RSpec.configuration.files_to_run.map do |file|
        RSpec::Core::Metadata.relative_path(File.expand_path(file))
      end
      zeros = loaded_files.to_h { |path| [path, 0.0] }
      zeros.merge(seconds_by_file)
    end
  end
end
