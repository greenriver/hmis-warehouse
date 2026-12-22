###
# Copyright Green River Data Group, Inc.
#
# License detail: https://github.com/greenriver/hmis-warehouse/blob/production/LICENSE.md
###

# frozen_string_literal: true

require 'fileutils'
require 'json'
require 'open3'
require 'tmpdir'

RSpec.describe 'bin/ci_bucket_plan.rb' do
  let(:script_path) { File.expand_path('../../bin/ci_bucket_plan.rb', __dir__) }
  # A fake repo root: the script globs spec files relative to its working directory.
  let(:root) { Dir.mktmpdir('ci_bucket_plan_spec') }
  let(:out_dir) { File.join(root, 'tmp/plan') }

  after { FileUtils.remove_entry(root) }

  def create_specs(*paths)
    paths.each do |path|
      full_path = File.join(root, path)
      FileUtils.mkdir_p(File.dirname(full_path))
      File.write(full_path, '')
    end
  end

  # samples_by_file: { './spec/a_spec.rb' => [41.2, 39.8] } or full sample hashes.
  def write_store(name, samples_by_file)
    files = samples_by_file.transform_values do |samples|
      samples.map { |sample| sample.is_a?(Hash) ? sample : { 'run' => 'seed', 's' => sample } }
    end
    path = File.join(root, name)
    FileUtils.mkdir_p(File.dirname(path))
    File.write(path, JSON.generate({ files: files }))
    path
  end

  def write_job_timings(dir, name, seconds_by_file)
    FileUtils.mkdir_p(File.join(root, dir))
    File.write(File.join(root, dir, name), JSON.generate({ files: seconds_by_file }))
  end

  def run_script(*args, prelude: nil)
    command =
      if prelude
        # Loads the script without running it, patches it, then runs the entry point.
        ['ruby', '-e', "load #{script_path.dump}; #{prelude}; CiBucketPlan.main(ARGV)", '--', *args]
      else
        ['ruby', script_path, *args]
      end
    Open3.capture3(*command, chdir: root)
  end

  def run_script!(*args)
    stdout, stderr, status = run_script(*args)
    raise "Script failed:\nSTDOUT: #{stdout}\nSTDERR: #{stderr}" unless status.success?

    stdout
  end

  def build!(timings:, buckets:)
    run_script!('build', '--timings', timings, '--buckets', buckets.to_s, '--out', out_dir)
    JSON.parse(File.read(File.join(out_dir, 'plan.json')))
  end

  def merge!(run_id:, timings: 'store/rspec_timings.json', samples: 'samples', out: 'store/rspec_timings.json')
    run_script!('merge', '--timings', timings, '--samples', samples, '--run-id', run_id, '--out', out)
    JSON.parse(File.read(File.join(root, out)))['files']
  end

  describe 'build' do
    it 'assigns every spec file exactly once and excludes system dirs' do
      create_specs(
        'spec/models/a_spec.rb',
        'spec/requests/b_spec.rb',
        'spec/system/rails/c_spec.rb',
        'spec/support/helper.rb',
        'drivers/foo/spec/models/d_spec.rb',
        'drivers/hmis/spec/system/hmis/e_spec.rb',
      )
      timings = write_store('timings.json', {})

      plan = build!(timings: timings, buckets: 2)
      assigned = plan['buckets'].flat_map { |bucket| bucket['files'] }

      expect(assigned).to contain_exactly(
        './drivers/foo/spec/models/d_spec.rb',
        './spec/models/a_spec.rb',
        './spec/requests/b_spec.rb',
      )
    end

    it 'packs largest first into the least-loaded bucket, deterministically' do
      seconds = { 'a' => 50, 'b' => 40, 'c' => 30, 'd' => 20, 'e' => 20, 'f' => 10, 'g' => 5, 'h' => 5 }
      create_specs(*seconds.keys.map { |name| "spec/#{name}_spec.rb" })
      timings = write_store('timings.json', seconds.to_h { |name, s| ["./spec/#{name}_spec.rb", [s]] })

      plan = build!(timings: timings, buckets: 3)
      again = build!(timings: timings, buckets: 3)

      expect(again).to eq(plan)
      # a → 1; b → 2 (lowest index among empty buckets); c → 3; d (tied with e, so first by path) → 3;
      # e → 2; f → 1 (1 and 3 tie at 50); g → 3; h → 3.
      expect(plan['buckets']).to eq(
        [
          { 'id' => 'ci_bucket_1', 'estimated_seconds' => 60.0, 'files' => ['./spec/a_spec.rb', './spec/f_spec.rb'] },
          { 'id' => 'ci_bucket_2', 'estimated_seconds' => 60.0, 'files' => ['./spec/b_spec.rb', './spec/e_spec.rb'] },
          {
            'id' => 'ci_bucket_3',
            'estimated_seconds' => 60.0,
            'files' => ['./spec/c_spec.rb', './spec/d_spec.rb', './spec/g_spec.rb', './spec/h_spec.rb'],
          },
        ],
      )
    end

    it 'balances a larger fixture within tolerance' do
      seconds = (1..200).to_h { |i| [format('./spec/f%03d_spec.rb', i), ((i * 37) % 97) + 1] }
      create_specs(*seconds.keys)
      timings = write_store('timings.json', seconds.transform_values { |s| [s] })

      plan = build!(timings: timings, buckets: 7)
      loads = plan['buckets'].map { |bucket| bucket['estimated_seconds'] }
      ideal = seconds.values.sum / 7.0

      # LPT packs this fixture to within 1s of ideal. Round-robin over the same sorted list spreads by
      # 83s, so a loose bound (e.g. the largest file, 98s) wouldn't catch a weaker packer.
      expect(loads.max - ideal).to be <= 5
      expect(loads.max - loads.min).to be <= 5
    end

    it 'estimates unknown files at the default and lists them, ignores deleted files, and takes the median' do
      create_specs('spec/known_spec.rb', 'spec/even_spec.rb', 'spec/new_spec.rb')
      timings = write_store(
        'timings.json',
        {
          './spec/known_spec.rb' => [100, 1, 7],
          './spec/even_spec.rb' => [10, 2, 4, 100],
          './spec/deleted_spec.rb' => [500],
        },
      )

      plan = build!(timings: timings, buckets: 1)

      expect(plan['unknown_files']).to eq(['./spec/new_spec.rb'])
      expect(plan['timings']).to eq(timings)
      # median(1, 7, 100) + median(2, 4, 10, 100) + 60 = 7 + 7 + 60.
      expect(plan['buckets'].first['estimated_seconds']).to eq(74.0)
      expect(plan['buckets'].first['files']).not_to include('./spec/deleted_spec.rb')
    end

    it 'estimates files missing from the store from the seed, without mixing it into real samples' do
      create_specs('spec/sampled_spec.rb', 'spec/seed_only_spec.rb', 'spec/new_spec.rb')
      timings = write_store('timings.json', { './spec/sampled_spec.rb' => [10] })
      seed = write_store('seed.json', { './spec/sampled_spec.rb' => [500], './spec/seed_only_spec.rb' => [200] })

      run_script!('build', '--timings', timings, '--seed', seed, '--buckets', '1', '--out', out_dir)
      plan = JSON.parse(File.read(File.join(out_dir, 'plan.json')))

      # sampled 10 (store only) + seed_only 200 (seed) + new 60 (default).
      expect(plan['buckets'].first['estimated_seconds']).to eq(270.0)
      expect(plan['unknown_files']).to eq(['./spec/new_spec.rb'])
    end

    it 'sorts each bucket by path and writes matching ci_bucket_N.txt files' do
      seconds = { 'z' => 10, 'y' => 9, 'b' => 8, 'a' => 7, 'm' => 6, 'c' => 5 }
      create_specs(*seconds.keys.map { |name| "spec/#{name}_spec.rb" })
      timings = write_store('timings.json', seconds.to_h { |name, s| ["./spec/#{name}_spec.rb", [s]] })

      plan = build!(timings: timings, buckets: 2)

      plan['buckets'].each do |bucket|
        expect(bucket['files']).to eq(bucket['files'].sort)
        list = File.read(File.join(out_dir, "#{bucket['id']}.txt")).split("\n")
        expect(list).to eq(bucket['files'])
      end
      expect(Dir.children(out_dir)).to contain_exactly('plan.json', 'ci_bucket_1.txt', 'ci_bucket_2.txt')
    end

    it 'exits non-zero when a file is dropped from the plan' do
      create_specs('spec/a_spec.rb', 'spec/b_spec.rb', 'spec/c_spec.rb')
      timings = write_store('timings.json', {})
      drop_a_file = <<~RUBY
        class CiBucketPlan
          alias_method :original_pack, :pack
          def pack(*)
            original_pack(*).tap { |buckets| buckets.first[:files].pop }
          end
        end
      RUBY

      _stdout, stderr, status = run_script(
        'build', '--timings', timings, '--buckets', '2', '--out', out_dir,
        prelude: drop_a_file
      )

      expect(status.success?).to be false
      expect(stderr).to include('1 files not assigned to a bucket')
      expect(File.exist?(File.join(out_dir, 'plan.json'))).to be false
    end

    it 'exits non-zero when a bucket is empty' do
      create_specs('spec/a_spec.rb', 'spec/b_spec.rb')
      timings = write_store('timings.json', {})

      _stdout, stderr, status = run_script('build', '--timings', timings, '--buckets', '3', '--out', out_dir)

      expect(status.success?).to be false
      expect(stderr).to include('Empty buckets: ci_bucket_3')
    end
  end

  describe 'merge' do
    before do
      create_specs('spec/a_spec.rb', 'spec/b_spec.rb', 'spec/c_spec.rb')
    end

    it 'appends samples, caps them at 5, and prunes files outside the glob' do
      write_store(
        'store/rspec_timings.json',
        {
          './spec/a_spec.rb' => [1, 2, 3, 4, 5].map { |s| { 'run' => "r#{s}", 's' => s } },
          './spec/b_spec.rb' => [{ 'run' => 'seed', 's' => 9 }],
          './spec/deleted_spec.rb' => [{ 'run' => 'seed', 's' => 9 }],
        },
      )
      write_job_timings('samples', 'ci_bucket_1.json', { './spec/a_spec.rb' => 6.0, './spec/b_spec.rb' => 8.5 })

      files = merge!(run_id: '100')

      expect(files).to eq(
        './spec/a_spec.rb' => [2, 3, 4, 5].map { |s| { 'run' => "r#{s}", 's' => s } } + [{ 'run' => '100', 's' => 6.0 }],
        './spec/b_spec.rb' => [{ 'run' => 'seed', 's' => 9 }, { 'run' => '100', 's' => 8.5 }],
      )
    end

    it "sums one file's time across two jobs into a single sample" do
      write_job_timings('samples', 'ci_bucket_1.json', { './spec/a_spec.rb' => 4.0 })
      write_job_timings('samples', 'ci_default.json', { './spec/a_spec.rb' => 1.5, './spec/b_spec.rb' => 2.0 })

      files = merge!(run_id: '100')

      expect(files).to eq(
        './spec/a_spec.rb' => [{ 'run' => '100', 's' => 5.5 }],
        './spec/b_spec.rb' => [{ 'run' => '100', 's' => 2.0 }],
      )
    end

    it "re-merging the same run replaces that run's sample in place and keeps samples it no longer reports" do
      write_store(
        'store/rspec_timings.json',
        {
          './spec/a_spec.rb' => [{ 'run' => '99', 's' => 1.0 }, { 'run' => '100', 's' => 2.0 }, { 'run' => '101', 's' => 3.0 }],
          './spec/b_spec.rb' => [{ 'run' => '99', 's' => 4.0 }, { 'run' => '100', 's' => 5.0 }],
        },
      )
      write_job_timings('samples', 'ci_bucket_1.json', { './spec/a_spec.rb' => 2.5 })

      files = merge!(run_id: '100')

      expect(files).to eq(
        './spec/a_spec.rb' => [{ 'run' => '99', 's' => 1.0 }, { 'run' => '100', 's' => 2.5 }, { 'run' => '101', 's' => 3.0 }],
        './spec/b_spec.rb' => [{ 'run' => '99', 's' => 4.0 }, { 'run' => '100', 's' => 5.0 }],
      )
    end

    it 'is idempotent when the same run is merged twice' do
      write_job_timings('samples', 'ci_bucket_1.json', { './spec/a_spec.rb' => 2.5 })

      first = merge!(run_id: '100')
      second = merge!(run_id: '100')

      expect(second).to eq(first)
      expect(second['./spec/a_spec.rb'].size).to eq(1)
    end

    it 'skips empty and unreadable job timing files and still merges the rest' do
      write_job_timings('samples', 'ci_bucket_1.json', { './spec/a_spec.rb' => 4.0 })
      # RSpec creates the --out file at startup; a killed run leaves it empty or truncated.
      File.write(File.join(root, 'samples', 'ci_bucket_2.json'), '')
      File.write(File.join(root, 'samples', 'ci_bucket_3.json'), '{"files": {"./spec/b_sp')

      stdout, stderr, status = run_script(
        'merge', '--timings', 'store/rspec_timings.json', '--samples', 'samples', '--run-id', '100',
        '--out', 'store/rspec_timings.json'
      )

      expect(status.success?).to be(true), "STDOUT: #{stdout}\nSTDERR: #{stderr}"
      expect(stderr).to include('Skipping empty timing file samples/ci_bucket_2.json')
      expect(stderr).to include('Skipping unreadable timing file samples/ci_bucket_3.json')
      files = JSON.parse(File.read(File.join(root, 'store/rspec_timings.json')))['files']
      expect(files).to eq('./spec/a_spec.rb' => [{ 'run' => '100', 's' => 4.0 }])
    end

    it 'does not create a store when no job reported timings' do
      _stdout, stderr, status = run_script(
        'merge', '--timings', 'store/rspec_timings.json', '--samples', 'samples', '--run-id', '100',
        '--out', 'store/rspec_timings.json'
      )

      expect(status.success?).to be true
      expect(stderr).to include('No file timings from run 100')
      expect(File.exist?(File.join(root, 'store/rspec_timings.json'))).to be false
    end

    it 'starts from an empty store when --timings is missing' do
      write_job_timings('samples', 'ci_bucket_1.json', { './spec/c_spec.rb' => 3.0 })

      files = merge!(run_id: '100', timings: 'store/missing.json', out: 'out/rspec_timings.json')

      expect(files).to eq('./spec/c_spec.rb' => [{ 'run' => '100', 's' => 3.0 }])
    end
  end
end
