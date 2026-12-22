#!/usr/bin/env ruby
###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'fileutils'
require 'json'
require 'optparse'

# Packs the unit spec files into CI buckets from per-file timings, and merges a run's timings back
# into the timings store. Stdlib only: it runs in the bare ruby image, with no bundle.
#
#   ruby bin/ci_bucket_plan.rb build --timings <path> [--seed <path>] --buckets <n> --out <dir>
#   ruby bin/ci_bucket_plan.rb merge --timings <store> --samples <dir> --run-id <id> --out <store>
#
# Spec paths are globbed relative to the working directory and normalized to `./...`, matching
# RSpec's `rerun_file_path` (which CiRspec::FileTimingFormatter keys its timings by).
class CiBucketPlan
  SPEC_GLOBS = ['spec/**/*_spec.rb', 'drivers/*/spec/**/*_spec.rb'].freeze
  # Every `type: :system` and `type: :rails_system` spec lives under a spec/system/ directory.
  SYSTEM_DIR = '/spec/system/'
  # Estimate for a file with no samples. Tune once real per-file timings accumulate.
  UNKNOWN_FILE_ESTIMATE = 60.0
  MAX_SAMPLES = 5
  LARGEST_FILES_LOGGED = 10

  class Error < RuntimeError; end

  def self.main(argv)
    command = argv.first
    case command
    when 'build' then new.build(**parse_build_options(argv.drop(1)))
    when 'merge' then new.merge(**parse_merge_options(argv.drop(1)))
    else raise Error, "Unknown command #{command.inspect}; expected build or merge"
    end
  rescue Error, OptionParser::ParseError => e
    warn "ERROR: #{e.message}"
    exit 1
  end

  def self.parse_build_options(argv)
    options = {}
    OptionParser.new do |opts|
      opts.on('--timings PATH') { |v| options[:timings_path] = v }
      opts.on('--seed PATH') { |v| options[:seed_path] = v }
      opts.on('--buckets N', Integer) { |v| options[:bucket_count] = v }
      opts.on('--out DIR') { |v| options[:out_dir] = v }
    end.parse!(argv)
    require_options!(options, timings_path: '--timings', bucket_count: '--buckets', out_dir: '--out')
    options
  end

  def self.parse_merge_options(argv)
    options = {}
    OptionParser.new do |opts|
      opts.on('--timings PATH') { |v| options[:timings_path] = v }
      opts.on('--samples DIR') { |v| options[:samples_dir] = v }
      opts.on('--run-id ID') { |v| options[:run_id] = v }
      opts.on('--out PATH') { |v| options[:out_path] = v }
    end.parse!(argv)
    require_options!(options, timings_path: '--timings', samples_dir: '--samples', run_id: '--run-id', out_path: '--out')
    options
  end

  def self.require_options!(options, flags)
    missing = flags.reject { |key, _| options.key?(key) }.values
    raise Error, "Missing #{missing.join(', ')}" if missing.any?
  end

  # Writes plan.json and one ci_bucket_N.txt per bucket into out_dir. A file with no samples in the
  # timings store is estimated from the seed, if given. The store can be missing files because a job
  # was killed or a spec failed. Seed values are never mixed into the median of real samples.
  def build(timings_path:, bucket_count:, out_dir:, seed_path: nil)
    raise Error, "--buckets must be at least 1, got #{bucket_count}" if bucket_count < 1
    raise Error, "Timings file not found: #{timings_path}" unless File.exist?(timings_path)
    raise Error, "Seed file not found: #{seed_path}" if seed_path && !File.exist?(seed_path)

    files = spec_files
    samples_by_file = read_store(timings_path)
    seed_by_file = seed_path ? read_store(seed_path) : {}
    estimates = {}
    unknown_files = []
    files.each do |path|
      samples = samples_by_file.fetch(path, [])
      samples = seed_by_file.fetch(path, []) if samples.empty?
      if samples.empty?
        estimates[path] = UNKNOWN_FILE_ESTIMATE
        unknown_files << path
      else
        estimates[path] = median(samples.map { |sample| sample['s'] })
      end
    end

    buckets = pack(estimates, bucket_count)
    verify!(buckets, files)

    plan = {
      buckets: buckets.map do |bucket|
        {
          id: bucket[:id],
          estimated_seconds: bucket[:estimated_seconds].round(1),
          files: bucket[:files].sort,
        }
      end,
      unknown_files: unknown_files,
      timings: timings_path,
    }
    write_plan(plan, out_dir)
    log_plan(plan, estimates)
    plan
  end

  # Adds one sample per file from this run's per-job timing files to the store. Writes nothing if no
  # job reported timings.
  def merge(timings_path:, samples_dir:, run_id:, out_path:)
    store = File.exist?(timings_path) ? read_store(timings_path) : {}
    puts "No timings store at #{timings_path}; starting from an empty store." unless File.exist?(timings_path)

    run_seconds = sum_run_samples(samples_dir)
    if run_seconds.empty?
      warn "WARNING: No file timings from run #{run_id}; leaving the store unchanged."
      return store
    end

    run_seconds.each do |path, seconds|
      samples = store.fetch(path, []).dup
      sample = { 'run' => run_id.to_s, 's' => seconds.round(3) }
      existing_index = samples.index { |s| s['run'] == sample['run'] }
      if existing_index
        samples[existing_index] = sample
      else
        samples << sample
      end
      store[path] = samples.last(MAX_SAMPLES)
    end

    known_files = spec_files.to_h { |path| [path, true] }
    pruned = store.select { |path, _| known_files.key?(path) }

    FileUtils.mkdir_p(File.dirname(out_path))
    File.write(out_path, JSON.pretty_generate({ files: pruned.sort.to_h }) + "\n")
    puts "Merged #{run_seconds.size} file timings from run #{run_id} into #{out_path} " \
         "(#{pruned.size} files, #{store.size - pruned.size} pruned)."
    pruned
  end

  # Spec files every bucket run covers: sorted, normalized to `./...`, without system specs.
  def spec_files
    SPEC_GLOBS.
      flat_map { |pattern| Dir.glob(pattern) }.
      map { |path| normalize(path) }.
      reject { |path| path.include?(SYSTEM_DIR) }.
      uniq.
      sort
  end

  # Largest first into the least-loaded bucket. Ties break by path, and between equally loaded
  # buckets by lowest index, so the same inputs always produce the same plan.
  def pack(estimates, bucket_count)
    buckets = Array.new(bucket_count) do |index|
      { id: "ci_bucket_#{index + 1}", estimated_seconds: 0.0, files: [] }
    end

    largest_first = estimates.sort_by { |path, seconds| [-seconds, path] }
    largest_first.each do |path, seconds|
      target = buckets.each_with_index.min_by { |bucket, index| [bucket[:estimated_seconds], index] }.first
      target[:files] << path
      target[:estimated_seconds] += seconds
    end
    buckets
  end

  # The coverage guarantee: every spec file runs in exactly one bucket, and no bucket is empty
  # (rspec with no file arguments would run the whole default pattern).
  def verify!(buckets, files)
    assigned = buckets.flat_map { |bucket| bucket[:files] }
    counts = assigned.tally

    missing = files - counts.keys
    duplicated = counts.select { |_, count| count > 1 }.keys
    unexpected = counts.keys - files
    empty = buckets.select { |bucket| bucket[:files].empty? }.map { |bucket| bucket[:id] }

    errors = []
    errors << "#{missing.size} files not assigned to a bucket: #{missing.first(10).join(', ')}" if missing.any?
    errors << "#{duplicated.size} files assigned more than once: #{duplicated.first(10).join(', ')}" if duplicated.any?
    errors << "#{unexpected.size} unknown files assigned: #{unexpected.first(10).join(', ')}" if unexpected.any?
    errors << "Empty buckets: #{empty.join(', ')}" if empty.any?
    raise Error, "Bucket plan failed verification:\n  #{errors.join("\n  ")}" if errors.any?
  end

  # Median of the sample values; the mean of the middle two for an even count.
  def median(values)
    sorted = values.map(&:to_f).sort
    middle = sorted.size / 2
    return sorted[middle] if sorted.size.odd?

    (sorted[middle - 1] + sorted[middle]) / 2.0
  end

  private

  def normalize(path)
    path.start_with?('./') ? path : "./#{path}"
  end

  def read_store(path)
    JSON.parse(File.read(path)).fetch('files')
  end

  # One file can be reported by more than one job (e.g. its describes ran in different tag-based
  # buckets), so times are summed per file across the run.
  def sum_run_samples(samples_dir)
    sample_files = Dir.glob(File.join(samples_dir, '*.json')).sort
    puts "No timing files found in #{samples_dir}." if sample_files.empty?

    sample_files.each_with_object(Hash.new(0.0)) do |sample_file, totals|
      seconds_by_file = read_job_timings(sample_file)
      next if seconds_by_file.nil?

      seconds_by_file.each do |path, seconds|
        totals[normalize(path)] += seconds.to_f
      end
    end
  end

  # RSpec creates the formatter's --out file at startup, so a job whose rspec was killed before the
  # formatter's close (OOM kill, segfault, second SIGINT) uploads an empty file. Skip it rather than
  # lose every other job's samples for the run.
  def read_job_timings(sample_file)
    contents = File.read(sample_file)
    if contents.strip.empty?
      warn "WARNING: Skipping empty timing file #{sample_file} (rspec likely exited before writing it)."
      return nil
    end

    JSON.parse(contents).fetch('files')
  rescue JSON::ParserError, KeyError => e
    warn "WARNING: Skipping unreadable timing file #{sample_file}: #{e.message}"
    nil
  end

  def write_plan(plan, out_dir)
    FileUtils.mkdir_p(out_dir)
    File.write(File.join(out_dir, 'plan.json'), JSON.pretty_generate(plan) + "\n")
    plan[:buckets].each do |bucket|
      File.write(File.join(out_dir, "#{bucket[:id]}.txt"), bucket[:files].join("\n") + "\n")
    end
  end

  def log_plan(plan, estimates)
    bucket_minutes = plan[:buckets].map { |bucket| [bucket[:id], bucket[:estimated_seconds] / 60.0] }
    largest = estimates.sort_by { |path, seconds| [-seconds, path] }.first(LARGEST_FILES_LOGGED)

    puts "Timings: #{plan[:timings]}"
    puts 'Estimated minutes per bucket:'
    bucket_minutes.each do |id, minutes|
      count = plan[:buckets].find { |bucket| bucket[:id] == id }[:files].size
      puts format('  %<id>-14s %<minutes>6.1f min  %<count>4d files', id: id, minutes: minutes, count: count)
    end
    puts format('Estimated max: %<max>.1f min', max: bucket_minutes.map(&:last).max)
    puts "#{LARGEST_FILES_LOGGED} largest files:"
    largest.each { |path, seconds| puts format('  %<seconds>8.1f s  %<path>s', seconds: seconds, path: path) }
    puts "Unknown files (#{UNKNOWN_FILE_ESTIMATE.to_i}s each): #{plan[:unknown_files].size}"
    plan[:unknown_files].each { |path| puts "  #{path}" }
  end
end

CiBucketPlan.main(ARGV) if __FILE__ == $PROGRAM_NAME
