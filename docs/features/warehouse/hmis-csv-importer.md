---
sources:
  - drivers/hmis_csv_importer/app/models/hmis_csv_importer/loader/loader.rb
  - drivers/hmis_csv_importer/app/models/hmis_csv_importer/loader/current_living_sit_id_regenerator.rb
  - drivers/hmis_csv_importer/app/models/hmis_csv_importer/importer/importer.rb
  - drivers/hmis_csv_importer/app/models/hmis_csv_importer/importer/pending_set.rb
  - drivers/hmis_csv_importer/app/models/hmis_csv_importer/hmis_csv_cleanup/base.rb
  - drivers/hmis_csv_importer/app/models/hmis_csv_importer/hmis_csv_cleanup/keep_current_living_situations_outside_export_range.rb
  - drivers/hmis_csv_importer/app/models/hmis_csv_importer/aggregated/base.rb
  - drivers/hmis_csv_importer/app/models/hmis_csv_importer/aggregated/combine_enrollments.rb
  - drivers/hmis_csv_importer/app/models/hmis_csv_importer/extensions/grda_warehouse/hud/project_extension.rb
  - app/controllers/projects_controller.rb
  - app/views/projects/edit.haml
  - app/models/grda_warehouse/hud/project.rb
  - app/javascript/controllers/confirm_change_controller.js
  - drivers/hmis_csv_importer/app/models/hmis_csv_importer/utility.rb
  - app/models/grda_warehouse/data_source.rb
  - docs/adr/0007-hmis-hud-import-cleanups-via-importer-extensions.md
---

# HMIS CSV Importer

This feature imports, normalizes, and validates HMIS CSV data in the HUD standard format into the data warehouse.

## Architecture

The importer operates in two distinct phases: Loading and Importing.

### Upload normalization

Before the Loader runs, the uploaded file is normalized into a plain, unencrypted zip. The rest of the importer reads uploads with rubyzip, which can open neither a `.7z` archive nor an encrypted zip.

- An encrypted zip is decrypted with `ZipCloak`.
- A `.7z` archive is extracted and rebuilt as a zip with the `7z` binary.
- A plain zip is left alone.

### Loader

The Loader (`HmisCsvImporter::Loader`) ingests raw CSV files from a directory. It normalizes file names and headers, detects the HUD CSV version, and loads the raw data into staging tables. It handles:

- Version detection and auto-migration of older formats.
- Normalization of CSV headers (case-insensitive mapping).
- Bulk loading of raw string data via PostgreSQL `COPY`.

### Pre-load filters

Four optional filters rewrite the CSVs before they are loaded. They run in a fixed order, and the order matters:

1. `UnlinkedRecordFilter` drops rows that reference no client or project and logs each discard, so it must see the original ids.
2. `CurrentLivingSitIdRegenerator` replaces `CurrentLivingSitID` with an MD5 of `EnrollmentID`, `PersonalID`, `InformationDate`, `CurrentLivingSituation`, and `DateCreated`, for vendors whose ids are row positions. Rows sharing those five values collapse to the first, even if other columns differ, and the rest are logged as discarded. It must run before the remapper because it digests the original ids.
3. `HudKeyRemapper` hashes `PersonalID` and `ProjectID` with `Export.SourceID`, when enabled on the data source.
4. `ProjectFilter`, when `limit_projects` is set. It runs last so it sees the same ids already in the warehouse.

### Importer

The Importer (`HmisCsvImporter::Importer::Importer`) processes the staged data into the warehouse. It validates the data, transforms it into typed records, and reconciles it with existing warehouse data.

## Key Concepts

### Staging vs Warehouse

Both live in the same PostgreSQL database but serve different purposes:

- **Staging tables** hold typed, validated rows from a single import run, identified by `importer_log_id`. Each HUD CSV version has its own set of staging models (e.g. `HmisCsvTwentySix::Importer::Client`).
- **Warehouse tables** (e.g. `GrdaWarehouse::Hud::Client`) hold the merged, authoritative state across all data sources and all imports.

Each staging model has a `warehouse_class` pointing to its warehouse counterpart. Both share the same `hud_key` column (e.g. `:PersonalID` for Client, `:EnrollmentID` for Enrollment). The `hud_key` is the HUD-defined record identifier used for matching — it is not the Rails primary key.

### Import Scope

Every import is scoped by three dimensions derived from the CSV files:

- **data_source_id** — the configured `DataSource` the import belongs to.
- **project_ids** — the `ProjectID` values present in `Project.csv`.
- **date_range** — `ExportStartDate..ExportEndDate` from `Export.csv`.

These define which warehouse rows the import is "authoritative" for. The `involved_warehouse_scope` class method on each staging model builds the base warehouse query for this scope. Each model overrides it to join through the appropriate association chain (e.g. Disability joins through Enrollment → Project).

Exits dated after `ExportEndDate` are outside the scope, because reporting-period exports don't send them.

Current Living Situations (CLS) dated after `ExportEndDate` are outside the scope too. `KeepCurrentLivingSituationsOutsideExportRange` is for vendors whose exports send only the CLS dated inside the range: with it enabled, the import never deletes a CLS dated before `ExportStartDate`. Those rows stay in the scope. The importer applies the extension's `narrow_deletable_scope` only to the final soft-delete and to the precalculated `removed` count, so a pre-range CLS the file sends still goes through the unchanged, incoming-older, and update checks.

Because no import deletes CLS dated before `ExportStartDate`, one deleted in the source HMIS stays live in the warehouse. Turning the extension off makes the next import soft-delete every pre-range CLS the file doesn't send.

With `CurrentLivingSitIdRegenerator` on, editing a field in the ID's digest (`EnrollmentID`, `PersonalID`, `InformationDate`, `CurrentLivingSituation`, `DateCreated`) changes the ID. An edit that moves `InformationDate` from before `ExportStartDate` into the range, or that changes a digest field on a pre-range row the file sends, leaves the old row live next to the new one. An edit that moves it from inside the range to before it soft-deletes the old row, and the new one is never sent.

### Pending set — The Central State Machine

The ingestion algorithm uses a "guilty until proven innocent" approach. At the start of ingestion, the ids of every in-scope warehouse row, soft-deleted rows included, go into a `PendingSet`, a session temp table per warehouse table. Each subsequent step either **removes** ids from the set (proving the row should survive) or leaves them. At the end, any row still in the set that is not already soft-deleted is soft-deleted.

Nothing is written to the warehouse rows to track this. Only rows the import inserts or updates get the new `ExportID`. Rows it does not insert or update from the file keep their old one: unchanged rows, rows kept because the incoming copy is older, rows this import soft-deletes, and Clients, Projects, Organizations and Users missing from the file but kept. Service history doesn't read an open enrollment's `ExportID`. It takes the enrollment's coverage end from the staging rows instead (see [Service History](service-history.md#how-far-an-open-enrollment-is-built)). Rows that are already soft-deleted and still absent keep their original `DateDeleted`. Imports no longer use `pending_date_deleted` to track pending rows; rows they insert or update still have it cleared to NULL.

Pending membership is always intersected with the live involved scope. A child row (such as a Service) whose enrollment was deleted or changed earlier in the same import drops out of the scope, so it is neither updated nor soft-deleted. The temp tables are dropped when `ingest!` ends, including on failure.

### `source_hash` — Change Detection

Each staging row gets a SHA-256 hash of its HUD columns (excluding ExportID) during pre-processing. The warehouse stores this hash too. If the hashes match, the record is unchanged. A NULL warehouse `source_hash` forces re-evaluation.

## Import Lifecycle

```
import!
  ├── pre_process!              # Type conversion, source_hash calculation, row validations
  ├── validate_data_set!        # Cross-record validations (e.g. unique primary keys)
  ├── aggregate!                # Optional: merge split enrollments
  ├── cleanup_data_set!         # Optional: fix known data quality issues
  ├── precalculate_change_counts # Estimate adds/removes for threshold checks
  ├── should_pause? check       # Abort if thresholds exceeded
  ├── ingest!                   # Reconcile staging → warehouse
  └── post_process              # Service history rebuild, duplicate detection, etc.
```

### Ingestion

Ingestion reconciles staged data with the warehouse in five passes:

**Pass 0 — Mark all as pending deletion.** Every in-scope warehouse row id, soft-deleted rows included, is added to the `PendingSet`. Export rows are skipped. The set is analyzed once filled.

**Pass 1 — Add new records.** Staging rows whose `hud_key` has no warehouse counterpart (within scope) are inserted. Records are upserted to handle cases where the key exists outside the scoped projects/date range.

**Pass 2 — Process existing records.** For rows present in both staging and warehouse, three checks run in sequence:
- **Unchanged**: If `source_hash` matches, remove the row from the `PendingSet`. The warehouse row is not written.
- **Incoming older**: If the staging `DateUpdated` is strictly older than the warehouse (day-level comparison), remove the row from the `PendingSet`. The warehouse is trusted. Skipped when this is the most recent export for the data source.
- **Apply updates**: Everything still pending at this point has newer or changed data. The warehouse row is overwritten from staging and leaves the `PendingSet`. Side effects: client demographics and enrollment service history are flagged for rebuild. A row whose write fails stays pending.

**Pass 3 — Remove pending deletes.** Anything still in the `PendingSet` existed in the warehouse within scope but was absent from the import, so it's soft-deleted unless it already was. `Enrollment.csv` is swept last: a dependent file's scope joins live enrollments, so rows under an enrollment the import removes are soft-deleted along with it instead of staying live. Clients are a special case: they are never hard-deleted, only flagged for re-evaluation (`source_hash` reset, only where it is not already NULL). A client is flagged when it has an enrollment open during the export range in a project of this data source whose `ProjectID` is in `Project.csv`.

**Pass 4 — Remove exits before the export range.** Soft-deletes exits dated before `ExportStartDate` for enrollments in `Enrollment.csv` whose `ExitID` is not in `Exit.csv`. These exits are outside the involved scope, so passes 0-3 can't reach them. The affected enrollments are already flagged for service history rebuild by pass 1, which upserts every enrollment in `Enrollment.csv` that is outside the involved scope with `processed_as = nil`. Runs only when `ExportPeriodType` is Reporting period, the only type that guarantees every enrollment in `Enrollment.csv` is active in the range. `precalculate_change_counts` includes these exits in the `Exit.csv` removed count, so record-count thresholds see them.

**After ingest — Post-ingest hooks.** Staging models may implement `after_ingest!`; the importer calls them for all data sources. Aggregators (`HmisCsvImporter::Aggregated::Base`) have their own no-op `after_ingest!`, which the importer calls after ingest; `CombineEnrollments` uses it to remove superseded exit-stage rows. Hooks receive `data_source`, and `project_ids` (from `Project.csv`). The FY2026 enrollment importer populates `project_pk` when the data source is an Open Path HMIS installation, setting it on all enrollments in the imported projects regardless of export date range.

### Post-process

After `ingest!` finishes and the import is marked complete (`complete_import`), `import!` and `resume!` call `post_process`. This runs **once per data source** (not per file), **only on successful imports** (not dry runs or paused imports), and handles data-source-level follow-up work such as service history rebuild, duplicate detection, CH enrollment maintenance, and CSV monitors; as well as OP HMIS-specific post-import work, such as queueing `Hmis::MigrateAssessmentsJob`.

### Pause thresholds

`GrdaWarehouse::ImportThreshold` defines error-count and record-count thresholds. Each needs both a minimum count and a minimum percent to be met. Whether a met threshold pauses the import or only sends a notification is a separate per-data-source flag. Change counts (`added`, `removed`) are only estimated before ingest when thresholds are configured, so a source without them has no pre-ingest counts; they are recomputed from the actual batches during ingest. Every dry run pauses, and a paused import has not touched warehouse tables. A user with `can_view_imports` resumes it from the uploads page.

## Cleanups and aggregators

Cleanups are per-data-source fixes applied on every import, instead of console runs that are easy to skip and not project-scoped (see [ADR 0007](../../adr/0007-hmis-hud-import-cleanups-via-importer-extensions.md)). They default off and are enabled by class name in the data source's `import_cleanups` setting, keyed by staging model. Cleanups run in `run_order`, lowest first.

- A pre-ingest cleanup works on the staging tables, scoped to the current `importer_log_id`, and must call `set_source_hash` after rewriting a row. Otherwise the warehouse row looks unchanged on the next import.
- A post-ingest cleanup works on warehouse rows after ingest. A failing post-ingest cleanup is reported to Sentry and does not fail the import.
- A cleanup may define `narrow_deletable_scope(scope, date_range:)` to narrow the warehouse rows the import may delete for its file. It doesn't touch staging.
- Don't write directly to `GrdaWarehouse::Hud` tables from a pre-ingest cleanup, and don't hard-code a CSV version's module. Resolve staging classes through `importable_file_class`.

`CombineEnrollments` is an enrollment aggregator. It merges back-to-back enrollments (next entry date equals previous exit date) from entry-exit shelters into one enrollment per run.  It is not limited to ES-Entry/Exit, but the most common use case is to convert ES-Entry/Exit into ES-NbN. It only acts on projects flagged `enrollments_combined`. Because it emits an enrollment and an exit per run, the `added` count can exceed the file's row count.

**Enabling.** The "Combine contiguous enrollments during import?" checkbox on the project edit page calls `Project#enable_enrollment_aggregation!`. It sets the project flag and adds the extension to the data source's `import_aggregators`, keeping any other aggregators. The checkbox is shown only to users with `can_manage_config?` who can edit the data source. Don't enable it on an HMIS data source except while migrating data into it. Turn it off once the migration is done: seeding copies every enrollment in the project into the aggregate tables, so combining could merge or remove enrollments entered in Open Path HMIS. `convert_to_aggregated!` (console) does the same and also seeds the aggregate tables immediately. The project page warns when the flag is on but the data source extension has been turned off.

**Seeding.** Enabling does not seed. `CombineEnrollments#prepare!` seeds the aggregate tables from the warehouse's existing enrollments and exits for each flagged, unseeded project at the start of the next import, so later imports merge across earlier ones. Only enrollments inside an import's date range are merged; older split enrollments outside the range stay as they are until a file covering them is imported. While the box is unchecked, imports keep updating the project's aggregate rows without merging, so re-checking it needs no re-seed.

**Related records.** Within a merged group, S is the first enrollment and F the last. Staged rows in other files that reference a combined-project enrollment follow these rules:

| Row is on | Result |
|---|---|
| S | Kept, except `DataCollectionStage` 3 rows when S differs from F, which are dropped |
| F, when F differs from S | Only `DataCollectionStage` 3 rows are kept, re-pointed to S. Everything else is dropped |
| Any other group member | Dropped |
| An enrollment that isn't a known group member | Dropped |
| An open enrollment | Kept (it is its own group) |

Dropping is intentional for every file, not only stage-tied ones. Events, Assessments, CurrentLivingSituation, and Services recorded on a merged-away enrollment are removed, not moved to S. Dropped rows are not imported. The warehouse rows they would have updated are soft-deleted by pass 3 when their enrollment is open during the import's range. After ingest, an exit-stage row imported for S replaces any other live exit-stage row on S in the same file. Services on merged-away enrollments are dropped, so the surviving enrollment carries no bed-night rows from them. Drop and re-point counts, and the number of superseded exit-stage rows soft-deleted after ingest (`superseded`), are recorded per file in the import log `summary` under `enrollment_aggregation`.

**Rolling windows.** A vendor that sends a rolling window stops sending S, and the records on it, once the window starts after S's night. The merged stay still overlaps the range, so S stays live and pass 3 would delete its records. `CombineEnrollments#narrow_deletable_scope` keeps a warehouse record on S while the file lacks the vendor enrollment the record came from: F for `DataCollectionStage` 3 rows, S for every other row. When the file has that enrollment, pass 3 deletes the record as usual. Like a cleanup's `narrow_deletable_scope`, it applies only to the final soft-delete and the precalculated `removed` count.

**Turning off.** Unchecking the box only clears the project flag. Aggregate rows and the data source extension stay as they are. Enrollments already merged stay merged until an import covers their dates: that import brings back the vendor's separate enrollments, exits, and records in its range. Imports still update the aggregate rows while the data source extension is on. If the extension is also removed, rows go stale until it is turned back on. Both directions ask for confirmation on the edit page.

## Manual Upload Source Check

Manual uploads (`UploadsController#create`) are checked before any job is queued. Automated S3 imports (`Importing::HudZip::FetchAndImportJob`) never reach the controller and are unaffected.

The destination is checked in two stages. A matching `SourceID` is itself evidence the file belongs to this data source, so nothing more is asked for. When it does not match, the user names the data source on the confirmation screen.

- **`SourceID` in `Export.csv`.** `HmisCsvImporter::UploadValidityCheck` reads only the `Export.csv` entry out of the uploaded zip, without expanding the archive. Entry lookup is case-insensitive and tolerates a nested directory. It runs against the request's own tempfile, before the attachment is stored, so no part of the archive is fetched back from storage during the request.
- **Typed data source name.** Asked for only on the confirmation screen, so only when the `SourceID` did not match. The user types the data source `short_name`; it is compared case-insensitively and stripped, and an empty box is rejected so a data source with no `short_name` cannot be confirmed by leaving it blank.

Four outcomes:

| Source check result | Outcome |
|------------------|---------|
| `SourceID` matches `data_source.source_id` | Enqueued, as before |
| Malformed zip, missing `Export.csv`, unparseable row | No Upload created, form re-rendered |
| File's `SourceID` blank, data source's `source_id` blank, or the two differ | Confirmation screen |
| Unverifiable — the archive could not be read | Confirmation screen |

Manual uploads do not support password-protected archives; only the automated S3 path supplies a password (`HmisImportConfig#zip_file_password`).

The Upload record and its `hmis_zip` attachment are created on the first POST, because an HTTP file input cannot repopulate across a re-render. The confirmation form posts back only the upload id plus the typed data source name. What the check observed is written to `uploads.export_source_check` on that first POST, so `#confirm` reads a stored server-side row rather than posted values or a second read of the archive. `dry_run` rides along as a checkbox on the confirmation form, preset from the upload form — it is not a column on `uploads`. An upload with `delayed_job_id IS NULL` and no acknowledgment was never enqueued; the uploads index labels it *Not confirmed* and links to `#show`, which re-renders the confirmation screen from the stored check. That same condition (`Upload#awaiting_confirmation?`) gates `#confirm`, so a confirmation cannot be re-posted to queue a second import of a file that was already acknowledged or already queued. *Cancel* on the confirmation screen, or navigating away, leaves the record and its attachment in place, reachable from the index; re-uploading the same file creates a second record rather than replacing the first.

### Overriding a `SourceID` mismatch

The `uploads.export_source_check` jsonb audit record (expected and observed `SourceID`, `SourceName`, export date range, `check_error`) is written when the upload is created; confirming adds the typed short name, the user and the timestamp and enqueues with `source_id_override: true`. That kwarg threads down through `Importing::HudZip::HmisAutoMigrateJob` → `Importers::HmisAutoMigrate::UploadedZip` → `Importers::HmisAutoMigrate::Base` → `HmisCsvImporter::Loader::Loader`, where `export_file_error` skips its own comparison and logs both values. It defaults to `false` at every level, so automated imports and any in-flight serialized jobs keep the check.

No separate permission gates the override: anyone with `can_upload_hud_zips` can confirm past a mismatch. The file check is therefore advisory, and the typed short name is what a user has to get right to push a mismatch through. The uploads index shows a *SourceID overridden* badge whose tooltip carries the expected and observed values; the rest of the audit record — typed short name, user, timestamp — is written to the column but not displayed anywhere.

An unverifiable archive does not set `source_id_override`. The check could not open it, but the Loader expands the archive before `export_file_error` runs and can read `Export.csv` itself, so its comparison is left in place. The acknowledgment records `check_error` alongside the rest of the audit row, which is how `Upload#source_id_overridden?` tells an unreadable archive from an `Export.csv` whose `SourceID` column is genuinely blank -- the latter does need the override, because the Loader rejects a blank value when the data source has a `source_id` configured.

When the Loader rejects `Export.csv` for a `SourceID` mismatch (including a blank `SourceID`), it writes the reason to `import_logs.import_errors`. The import log page shows it in a red alert, and the import and upload lists show "failed".

A blank `SourceID` is a legitimate export, not an error. Per the FY2026 HMIS CSV spec, `SourceID` may be null when `SourceType <> 1`, in which case `SourceName` identifies the responsible organization.

## Validation

Data quality is enforced via `HmisCsvValidation`. Two severity tiers:

- **Error** (`skip_row? = true`): Row excluded from staging. Examples: missing required field, field too long, duplicate primary key.
- **Validation** (`skip_row? = false`): Row imported but issue logged. Examples: missing optional field, value not in expected set.

Cross-record validators (e.g. `UniqueHudKey`) run after pre-processing on the full staged dataset.

## Log Models

Each import run produces a chain of records that connect the UI to internal state:

- `GrdaWarehouse::Upload` — the user-submitted ZIP file. Belongs to a `DataSource`, holds the attached file (`hmis_zip`), and tracks upload progress. Visible in the UI at `/uploads`.
- `GrdaWarehouse::ImportLog` — top-level import record shown in the UI at `/imports/:id`. STI base class. Linked from `Upload` via `import_log`.
- `HmisCsvImporter::ImportLog` — STI subclass that links to the loader and importer logs via `loader_log` and `importer_log` associations.
- `HmisCsvImporter::Loader::LoaderLog` — tracks the loader phase: per-file row counts, timing, errors.
- `HmisCsvImporter::Importer::ImporterLog` — tracks the importer phase: `status` (including `paused` / `resuming`), `summary` (per-file add/remove/unchanged counts), and `phase_metrics` (per-phase timing and query diagnostics).

To trace a specific import from a Rails console: `GrdaWarehouse::ImportLog.find(1234).importer_log`.

## Jobs

Imports run asynchronously on the `long_running` Delayed Job queue.

- `Importing::HudZip::HmisAutoMigrateJob` — entry point for user-uploaded imports. Holds a per-data-source advisory lock and re-queues if the lock is held.
- `Importing::HudZip::FetchAndImportJob` — scheduled entry point that pulls zips from a data source's configured S3 bucket and imports them.
- `Importing::HudZip::ResumeHmisImportJob` — resumes an import that was paused at a threshold check.
- `HmisCsvImporter::Cleanup::Expire*Job` — periodic cleanup of expired staging data.

- `post_process` enqueues additional jobs onto the same `long_running` queue — for example service history rebuilds (`ServiceHistory::RebuildEnrollmentsByBatchJob`) and, for OP HMIS data sources, `Hmis::MigrateAssessmentsJob` (see [Post-process](#post-process)).

The importer does not wrap its run in a surrounding transaction. Import jobs acquire a
per-data-source advisory lock so that only one import runs at a time for a given data source.

## Gotchas

- Set-based statements over the import scope run inside `GrdaWarehouseBase.disable_nestloop`, and the importer analyzes each `PendingSet` after it is filled and after the unchanged and incoming-older passes, because the planner otherwise picks a nested-loop join and autovacuum never analyzes temp tables. Removing either can change run time by orders of magnitude on large sources.
- `mark_tree_as_dead` only inserts ids into the `PendingSet` and does not write warehouse rows, so it needs no `retry_on_deadlock`.
- The `PendingSet` lives on one connection. `ingest!` must stay on a single connection and drops the temp tables in an `ensure`.
- `mark_incoming_older` is skipped when the incoming export is the newest for the data source. The newest export is trusted regardless of `DateUpdated`.
- Clients are never deleted by an import and are updated one row at a time, so large client changes are the slow path.
- `after_ingest!` hooks receive the HUD `ProjectID`s from `Project.csv`, not warehouse project ids, and run for every data source. Each hook decides whether to act.
- For HMIS data sources, files the CSV version lists as HMIS-owned are silently ignored even if they are in the zip.
- The Loader deletes the extracted directory when it finishes, including on failure.
- `HmisCsvImporter::Utility.clear!` truncates every loader, importer, aggregated, and log table. It only refuses to run in production, so never run it against a development database.
