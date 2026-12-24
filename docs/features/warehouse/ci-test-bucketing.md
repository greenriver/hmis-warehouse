---
sources:
  - bin/ci_matrix_router.rb
  - bin/ci_bucket_plan.rb
  - lib/ci_rspec/file_timing_formatter.rb
  - .github/workflows/rails_tests.yml
---

# CI Test Bucketing & Routing System

The CI parallelizes the RSpec test suite by packing spec files into balanced groups ("buckets") from per-file timings, and routes system tests to specialized environments.

## Core Mechanics

### 1. Bucket Plan (`bin/ci_bucket_plan.rb build`)
The `determine_matrix` job packs every unit spec file (everything under `spec/` and `drivers/*/spec/` except `spec/system/` dirs) into `CiMatrixRouter::UNIT_BUCKET_COUNT` buckets, largest first, and uploads the result as the `ci-bucket-plan` artifact: one `ci_bucket_N.txt` file list per bucket, plus `plan.json`. The build fails if any file is unassigned or any bucket is empty, so no spec is skipped and no job runs the whole suite. Each bucket job runs `rspec` on its file list, sorted by path, so files run in the same relative order as a full alphabetical run.

### 2. Timings (`bin/ci_bucket_plan.rb merge`)
Each bucket job records per-file wall time with `CiRspec::FileTimingFormatter`. On pushes to `main`, the `update_timings` job merges those into a timings store kept in the GitHub Actions cache (`rspec-timings-v1-*`), keeping the last 5 samples per file. A file with a failed example, or one cut short by an abort, adds no sample for that run. The nightly cache cleanup (`scheduled_gh_cache_cleaning.yml`) keeps the newest store on `main`.

The plan packs on the median. A file with no samples in the store uses its time from the committed seed, `.github/rspec_timings.json`, or `CiBucketPlan::UNKNOWN_FILE_ESTIMATE` if the seed doesn't have it either. If no cache entry exists, the whole plan comes from the seed.

Bucket membership is repacked on every run, so a file's neighbors in a job can change after any `main` push. An order-dependent spec can fail from a neighbor its PR didn't touch.

### 3. Matrix Routing (`bin/ci_matrix_router.rb`)
A standalone Ruby script determines which test categories (Unit, HMIS System, Warehouse System) should run.
*   **Sharding**: It creates one `ci_bucket_N` job per bucket, carrying a `bucket` flag.
*   **Arms**: It also adds a `ci_auth` job carrying an `auth` flag and **no `bucket` flag**. The "Run tests" step is gated on `bucket` (or a focus path), so `ci_auth` skips it and runs only the auth/logging arms.
*   **Logic**: It determines the matrix based on the event type and commit message flags.

### 4. Auth Arms (`AUTH_METHOD`)

Devise is being sunset, so **CI's default arm is JWT**: every bucket's "Run tests" step sets
`AUTH_METHOD=jwt` plus the IdP env, and `spec/rails_helper.rb` excludes `:devise_only` from such a
run. A step on `ci_auth`, gated on the `auth` matrix flag, runs `--tag devise_only`
under `AUTH_METHOD=devise`, and fails if the tag selects nothing. An arm-specific spec — or
`describe`, or single `it` — carries `:devise_only` or `:jwt_only` and nothing else. Do not add an
`if: AuthMethod.devise?` or `if: AuthMethod.jwt?` gate; `spec/lib/auth_method_arm_tags_spec.rb`
fails the build on either. `lib/auth_method.rb` still defaults to Devise, so the logging step, both
system-test jobs, and any local `rspec` run under it.

To reproduce a default-arm CI failure locally:

```bash
AUTH_METHOD=jwt IDP_AUD=test-aud ISS_URL=https://idp.example.test \
  JWKS_URL=https://idp.example.test/jwks JWT_ALGORITHM=RS256 bundle exec rspec <path>
```

---

## Developer Workflows

### Standard CI Run
By default, every Pull Request triggers:
1.  **Unit/Functional Tests**: Sharded into parallel buckets.
2.  **HMIS System Tests**: A dedicated job that builds the React frontend.
3.  **Warehouse System Tests**: A dedicated job for Rails-side system tests.

### Targeted Test Execution (Focused Runs)
If you are debugging a specific test, you can bypass the full suite to save time. This triggers a "Focused Run" with exactly one job running only the requested tests.

#### Trigger via Commit Message
Add `ci-focus: <path>` to your commit message.
*   **Single file**: `git commit -m "debugging [ci-focus: spec/models/user_spec.rb]"`
*   **Directory**: `git commit -m "debugging [ci-focus: spec/requests]"`

#### Available Flags
Flags can be included anywhere in the commit message (**outside** of the `ci-focus` brackets):
*   `with-okta`: Runs Okta request specs (Omniauth/Sessions).
*   `with-logging`: Runs the 5-way logging configuration matrix.
*   `testkit-check-all-results`: Ignores the `skip` option in table comparisons, forcing all cells to be checked.

**Example combining focus and flags:**
`git commit -m "debugging [ci-focus: drivers/hud_spm_report/spec/models/datalab_testkit/all_projects_spec.rb] testkit-check-all-results"`

#### Trigger via GitHub UI
1. Go to **Actions** -> **Rails Tests** -> **Run workflow**.
2. Enter the path in **test_path** and check any required flags.

---

## Reproducing a Bucket Failure Locally

Download the `ci-bucket-plan` artifact from the failing run and, from the repo root, run that bucket's list with the same env as CI's "Run tests" step:

```bash
EAGER_LOAD=true AUTH_METHOD=jwt IDP_AUD=test-aud ISS_URL=https://idp.example.test \
  JWKS_URL=https://idp.example.test/jwks JWT_ALGORITHM=RS256 \
  bundle exec rspec $(cat ci_bucket_N.txt)
```

The files run in the same order as in CI. Without `AUTH_METHOD=jwt` the run uses the Devise arm (see *Auth Arms*), which runs a different set of examples.

## Maintenance

Buckets rebalance themselves from the timings store; there is no manual rebalancing. If the plan's logged estimated max drifts well above target, change `CiMatrixRouter::UNIT_BUCKET_COUNT`.
