---
sources:
  - app/models/grda_warehouse/tasks/service_history/enrollment.rb
  - app/models/grda_warehouse/tasks/project_cleanup.rb
  - app/models/grda_warehouse/tasks/client_cleanup.rb
  - app/models/concerns/hud_concerns/enrollment.rb
  - drivers/hmis/app/models/hmis/hud/enrollment.rb
  - drivers/hmis/app/graphql/mutations/split_household.rb
  - app/models/grda_warehouse/service_history_service.rb
  - app/models/grda_warehouse/service_history_service_materialized.rb
  - app/models/grda_warehouse/warehouse_clients_processed.rb
  - app/jobs/importing/run_daily_imports_job.rb
  - app/jobs/update_warehouse_clients_caches_job.rb
  - app/models/grda_warehouse/tasks/service_history/purge_for_deleted_data_sources.rb
  - app/models/concerns/service_history/builder.rb
  - app/models/grda_warehouse/tasks/service_history/prepare_invalidated_client_for_rebuild.rb
  - drivers/hmis/app/models/hmis/hud/concerns/service_history_queuer.rb
  - drivers/hmis_csv_importer/app/models/hmis_csv_importer/extensions/grda_warehouse/hud/enrollment_extension.rb
  - drivers/hmis_csv_twenty_twenty_six/app/models/hmis_csv_twenty_twenty_six/extensions/grda_warehouse/hud/enrollment_extension.rb
---

# Service History

Service history is a flattened, day-by-day record of each client's enrollments, built from HUD source data. `GrdaWarehouse::ServiceHistoryEnrollment` (`service_history_enrollments`) holds the entry and exit rows for each enrollment, and `GrdaWarehouse::ServiceHistoryService` (`service_history_services`) holds one row per service day. Reports, cohorts, and CAS read it directly or through the per-client cache in `GrdaWarehouse::WarehouseClientsProcessed`.

This doc covers how service history is built, when it is rebuilt, and that cache. How episodes and chronic homelessness are calculated from it is covered in [Homeless Episodes](homeless-episodes.md).

## Service History Generation

The core logic is `GrdaWarehouse::Tasks::ServiceHistory::Enrollment#rebuild_service_history!`. Enrollments with an entry date before `EARLIEST_ALLOWED_DATE` get no service history.

`ServiceHistory::RebuildEnrollmentsByBatchJob` rebuilds each enrollment on its own and records a failure in the enrollment's `processing_error` (cleared on success), so one failing enrollment doesn't stop the batch.

The system uses two strategies to keep service history current:

- **Full rebuild:** When source data has changed (detected via hash mismatch), the system deletes the enrollment's existing service history and regenerates it from scratch.
- **Incremental patch:** When the source data hash still matches but an open enrollment has advanced past its last build date (e.g., a new calendar day), the system appends only the missing days without touching existing records.

The generation logic differs based on the program type:

- **Night-by-Night (NBN) Programs:** A `ServiceHistoryService` record is created for each bed night service in the source data. Other service types don't create days.
- **Entry/Exit Programs:** For programs like Entry/Exit shelters, Transitional Housing, and Permanent Housing, the system builds `ServiceHistoryService` records for each day from the client's entry date through the day before their exit date. When the entry and exit dates are the same we include that day. Days are built no later than the end of next year, because some sources send exit dates far in the future. [How far an open enrollment is built](#how-far-an-open-enrollment-is-built) covers enrollments with no exit.
- **Street Outreach & Contact Extrapolation:** A Street Outreach project with any Current Living Situation records is tracked night by night, and each contact date becomes a service day. An SO project without them is tracked entry/exit. When the `so_day_as_month` configuration flag is enabled—or when a project is configured to extrapolate contacts—we expand each recorded contact to fill its full calendar month (including days before the contact within that month, never past today). These filled-in days are stored as `extrapolated` rows, separate from the `service` rows for actual contacts, so consumers can include or exclude them. A single contact in a month counts as a full month of engagement for HUD reporting purposes, so this gives downstream reports and chronic-homelessness calculations a continuous timeline rather than isolated contact points.

### How far an open enrollment is built

`build_until` sets the last date built for an enrollment with no exit. It also limits which bed-night services and Current Living Situations are read.

- **Operational HMIS data sources** (`data_source.hmis?`): today.
- **CSV-imported data sources:** the latest `min(effective_export_end_date, ExportEndDate)` among the exports whose imports included the enrollment and finished, capped at today. An export without `effective_export_end_date` is skipped, because ingest writes that date last. `Enrollment#import_coverage_end_date` (added by the HMIS CSV importer driver) finds these exports from the importer staging rows for the enrollment, so exports imported out of order don't move the date backward.
- **Fallback:** when no 2026 staging rows survive, the enrollment's own `export` (its `ExportID`) is used. With no export, today is used.

The enrollment's `ExportID` can't be used directly. An import doesn't write unchanged rows, so an unchanged open enrollment keeps the `ExportID` of the import that last changed it (see [HMIS CSV Importer](hmis-csv-importer.md)).

## Homelessness Classification

Each `ServiceHistoryService` row carries two boolean flags — `homeless` and `literally_homeless` — that downstream reports and scopes use to filter service days. The values are determined by the enrollment's project type and, for Permanent Housing, by the move-in date:

| Project type | `homeless` | `literally_homeless` |
|---|---|---|
| ES, SO, SH, TH | `true` | `true` for ES/SO/SH; `false` for TH |
| PH before move-in date, or without one | `nil` | `nil` |
| PH on or after move-in date | `false` | `false` |
| All other project types (Services Only, Other, Day Shelter, HP, CE) | `nil` | `nil` |

The move-in day is the first `false` day. The flip uses the enrollment's own `MoveInDate`, not the household-derived `move_in_date` copied onto the `ServiceHistoryEnrollment` row. PH includes RRH of every sub-type, so an RRH: Services Only enrollment with a move-in date is `homeless: false` from that date. [Project Type Classification](project-type-classification.md) explains how this differs from the project `residential` scopes.

A `nil` value means the day is neither homeless nor not-homeless — it will not appear in `homeless` or `non_homeless` scopes. This three-state design lets reports distinguish "known homeless," "known housed," and "not categorized" service days. The episode rules in [Homeless Episodes](homeless-episodes.md) read these flags directly: `literally_homeless = true` nights keep an episode open, `homeless = false` and TH nights count toward a housed break.

## Storage & Performance Considerations

`service_history_services` is among the largest tables in the warehouse, so it is range-partitioned by year, with one partition per year from 2000 to 2050 and an overflow table for dates outside that range. Queries use the parent table, and PostgreSQL prunes partitions by date, so a query without a `date` predicate scans every partition. The `service_between`, `on_date`, and `homeless_between` scopes add one. The range is fixed in both the schema and `ServiceHistoryService.table_years`, so adding a year needs a schema change and a `table_years` update.

Per-client analytic queries, including the `WarehouseClientsProcessed` cache, read the `service_history_services_materialized` view (`GrdaWarehouse::ServiceHistoryServiceMaterialized`) instead of the partitions. A per-client query has no `date` predicate, so on the partitioned table it would scan every partition. The view is a single table indexed on `client_id`. The nightly job refreshes it after generation. The refresh is a plain `REFRESH MATERIALIZED VIEW`, which blocks readers while it runs.

The view is defined as `select * from service_history_services`, and PostgreSQL fixes a view's column list when the view is created. A column added to `service_history_services` is missing from the view, and a refresh doesn't add it. `ServiceHistoryServiceMaterialized.rebuild!` drops and recreates the view with its indexes. The `service_history_services_materialized_rebuild_and_process` queued task in `TaskQueue` runs it and then updates the `WarehouseClientsProcessed` cache.

## When Service History Records Are Updated

Service history uses a hash-based caching mechanism to avoid unnecessary rebuilds. Each enrollment stores a `processed_as` hash that represents the state of the source data at the time the service history was last generated. The hash is compared only when an enrollment is processed. The nightly job processes every invalidated enrollment and every enrollment open in the last year, so a change to an older enrollment is picked up only once something invalidates it.

### Automatic Rebuild Triggers

The hash covers the enrollment, its exit, its services (for every project type), its destination client, and, for Street Outreach, its Current Living Situations. It includes each record's update and delete timestamps, so any change to those records counts, not only changes to the dates. A client merge changes the destination client and so the hash. `GrdaWarehouse::Tasks::ServiceHistory::Enrollment#calculate_hash` defines the exact columns.

Two consequences of what the hash covers:

- The hash covers `ProjectID`, not the project's type. A type change is caught by `ProjectCleanup` (see [Project changes caught by `ProjectCleanup`](#project-changes-caught-by-projectcleanup)), which forces the rebuild. Until the nightly job runs, flags reflect the old type.
- Current Living Situations are hashed only for Street Outreach projects, so a CLS change on any other enrollment doesn't trigger a rebuild.

Feature code doesn't write to `service_history_enrollments` or `service_history_services`. `GrdaWarehouse::Tasks::ServiceHistory::Enrollment` generates the rows. Besides each enrollment's own rebuild, rows are deleted only by the cleanup and purge tasks, by `Enrollment.ensure_there_are_no_extra_enrollments_in_service_history` after each HMIS CSV import, by `PrepareInvalidatedClientForRebuild` for invalidated clients (run from `ServiceHistory::Builder.queue_clients`, and from `Client#merge_from` for the previous destination client), and by `Client#force_full_service_history_rebuild` (see [Invalidating a destination client](#invalidating-a-destination-client)). Other code invalidates the enrollment or client and lets the builder run. Rebuilds are enqueued through `GrdaWarehouse::Tasks::ServiceHistory::Enrollment.queue_enrollments`, which takes the advisory lock and skips ids already queued, rather than by enqueuing the batch job directly.

### Project changes caught by `ProjectCleanup`

`ProjectCleanup` runs nightly and after each [HMIS CSV import](hmis-csv-importer.md). It automatically detects and fixes several types of project-related inconsistencies:

- **Project moves:** When a project is moved to a different organization, the organization on its service history rows is updated in place and the enrollments are invalidated, so the rows stay available while the rebuild runs. Rows whose project no longer exists are deleted.
- **Project type changes:** When the project type on service history rows doesn't match the project, the rows get the project's type and the enrollments are invalidated
- **Homeless status mismatches:** When the `homeless` or `literally_homeless` flags in service history don't match what they should be for the project's type (checked for the last 2 years), enrollments are invalidated
- **Project name changes:** Project names in service history are automatically updated when they don't match the source

### Automatic Rebuild via HMIS Edits

The operational HMIS also triggers rebuilds, alongside the CSV importer and the nightly cleanup tasks. When records are saved through the HMIS app, model callbacks clear the enrollment's processed state and queue processing of unprocessed enrollments.

Four models carry this behavior: `Hmis::Hud::Enrollment`, `Hmis::Hud::Exit`, `Hmis::Hud::Service`, and `Hmis::Hud::CurrentLivingSituation`. Each checks whether the fields relevant to a service history rebuild actually changed before doing anything — saves that touch unrelated fields are ignored. Exit, Service, and CLS records invalidate their **parent enrollment** rather than themselves, since service history is keyed by enrollment.

`Hmis::Hud::Concerns::ServiceHistoryQueuer` skips queuing when a rebuild is already queued, so rapid edits don't pile up jobs.

### Invalidating enrollments

Two methods clear an enrollment's processed state:

| Method | Defined on | Clears | Scope |
|---|---|---|---|
| `invalidate_processing!` (instance and relation) | `HudConcerns::Enrollment`, so every enrollment model | `processed_as` and `processed_hash` | Only the given enrollment(s) |
| `invalidate_source_data!` | `GrdaWarehouse::Tasks::ServiceHistory::Enrollment` only | `processed_as` | The enrollment and every enrollment sharing its `HouseholdID` and `data_source_id` |

`processed_as` is the column that controls rebuilds: `service_history_valid?` compares it to `calculate_hash`.

Neither method enqueues a rebuild. The caller enqueues one separately, as in "Manual Rebuild Process" below.

### Invalidating a destination client

`Client#invalidate_service_history` deletes the client's `WarehouseClientsProcessed` row and changes nothing else. The client's enrollments and their `processed_as` are untouched, and no rebuild starts. The missing row matters only to `GrdaWarehouse::Tasks::ServiceHistory::Add`, which selects every destination client without a row, whoever invalidated it. The sanity check, client cleanup, and merges run `Add` right after invalidating. `Add` selects clients only by the missing row, not by enrollment state. A stale or unprocessed enrollment on a client that still has its row is left to `Enrollment.batch_process_unprocessed!` and the nightly date-range pass.

`Add` passes the selected clients to `ServiceHistory::Builder.queue_clients`. For each client, `GrdaWarehouse::Tasks::ServiceHistory::PrepareInvalidatedClientForRebuild` deletes the rows no rebuild will replace and clears `processed_as` on the client's source enrollments. Clearing `processed_as` is what makes those enrollments need a rebuild. `queue_clients` then queues every source enrollment. Each job's `service_history_valid?` check fails because `processed_as` is cleared, so every rebuildable enrollment is rebuilt in full. `Add` recreates the `WarehouseClientsProcessed` row through `update_cached_counts` right after queuing, without waiting for the jobs, so a client can have its row back while its rebuilds are still pending.

Each rebuild swaps an enrollment's entry and exit rows in one transaction, so those stay readable throughout; its day rows are missing between that commit and the bulk insert of day rows that follows it. An enrollment whose rebuild fails before that transaction commits keeps its old rows, with its `processing_error` set. One that fails in the day-row insert keeps its new entry and exit rows without day rows, with `processing_error` set and `processed_as` still cleared, so `Enrollment.batch_process_unprocessed!` rebuilds it again.

`Client#force_full_service_history_rebuild` instead deletes the client's `service_history_enrollments` rows immediately, so the client has no service history until the rebuild runs. `Project#destroy_dependents!` calls it on the destination clients of the project's source clients, and `IdentifyDuplicates` calls it on previously deleted destination clients it restores.

`Client#merge_from` invalidates both clients rather than deleting all their rows, so each keeps its service history readable until `Add` rebuilds it. The enrollments that moved have no rows under the surviving client until then. `merge_from` runs the preparation step on the previous destination client itself, so that client's rows for the moved enrollments are deleted with the merge; left to `Add`, they would stay if anything recreated that client's `WarehouseClientsProcessed` row before `Add` ran. The exception is a previous destination client left with no source clients: `merge_from` destroys it and deletes its rows immediately with `force_full_service_history_rebuild`, because `Add` never selects a deleted client.

### Reprocessing a whole household

Rebuilding one enrollment doesn't rebuild the rest of its household, so the caller is responsible for invalidating every affected member. Each `ServiceHistoryEnrollment` row carries values derived from the other members of its household, such as the head of household, age counts, family and youth flags, and the inherited move-in date. The hash covers only the enrollment's own rows, so a change to one member leaves the others' rows stale.

For example, if one member of a household with an adult and a child is deleted, the remaining adult's row still reports `other_clients_under_18: 1` until that adult's enrollment is also invalidated and rebuilt. The same applies when the HoH changes, when a member is added or moved between households, or when the HoH's move-in date changes.

Callers use `invalidate_source_data!`, or invalidate each affected member, as the HMIS `SplitHousehold` mutation does.

### Nightly ordering

`RunDailyImportsJob` generates service history after duplicate identification and project and client cleanup. Identifying duplicates first means a merge done tonight is reflected in tonight's service history, because the destination client id is part of the hash. Generation starts with `GrdaWarehouse::Tasks::ServiceHistory::PurgeForDeletedDataSources`, which deletes the service history rows of data sources soft-deleted at least 24 hours earlier. Client cleanup runs again after generation. [Background Jobs](background-jobs.md) has the full phase order.

### Manual Rebuild Process

The steps below are required in two situations: targeted developer intervention, and **any console-level data fix**. When records are corrected directly via `update_columns`, `update_all`, raw SQL, or bulk import, the model callbacks do not fire — neither the processed-state clear nor the job enqueue happens automatically. The operator must perform both steps explicitly.

To manually trigger a service history rebuild for specific enrollments:

```ruby
# Invalidate an enrollment and the rest of its household.
# invalidate_source_data! exists only on the ServiceHistory task class.
enrollment = GrdaWarehouse::Tasks::ServiceHistory::Enrollment.find(enrollment_id)
enrollment.invalidate_source_data!

# Or invalidate all enrollments for a project (this covers whole households)
GrdaWarehouse::Hud::Enrollment.where(
  ProjectID: project_id,
  data_source_id: data_source_id
).invalidate_processing!

# Queue for reprocessing
GrdaWarehouse::Tasks::ServiceHistory::Enrollment.queue_batch_process_unprocessed!
```

For a single enrollment, you can also directly call:

```ruby
enrollment.rebuild_service_history!
```

This will check the hash and rebuild, patch, or no-op as appropriate. To force a full rebuild regardless of hash state, invalidate first:

```ruby
enrollment.invalidate_source_data!
enrollment.rebuild_service_history!
```

## Cached Service History Data (`WarehouseClientsProcessed`)

While Service History provides the day-by-day foundation, many features don't query it directly. Instead, they rely on **pre-computed aggregations** stored in the `WarehouseClientsProcessed` table for performance.

### What Gets Cached

`last_chronic_date` is the most recent literally homeless date, not a chronic homelessness determination.

The homeless-day counts read the materialized view, not the live table, and exclude days that overlap a `homeless: false` PH day (and TH, for the literal variants). Extrapolated days are dropped from most-recent dates unless the `ineligible_uses_extrapolated_days` config is on.

The nightly full update also fills cohort and CAS fields, such as ongoing-enrollment flags by project type, household members, and CAS match fields, but only for clients on an active cohort or active in CAS. Other clients in that run skip those fields.

### When the Cache Is Updated

The cache is updated automatically by:

1. **Daily Import Job**: `RunDailyImportsJob` automatically updates cached counts for all clients (from the past year) after service history generation completes
2. **Daily Cohort Preparation**: `Cohort.prepare_active_cohorts` runs several times a day (via the scheduled `warm_cohort_cache` rake task) and updates the cache for a set of clients who are on the cohort.
3. **On-Demand Jobs**: `AddCohortClientsJob` updates the cache when clients are added to cohorts

`GrdaWarehouse::Tasks::ServiceHistory::Add` also updates the cache for the clients it processes. Outside those scheduled places, `UpdateWarehouseClientsCachesJob.perform_later(client_ids: [ids])` updates specific clients. It takes an advisory lock and requeues itself if another update holds it.

With no client ids, `update_cached_counts` covers only clients with an enrollment open in the last year. Older clients keep stale rows until their ids are passed explicitly.

Because the counts read the materialized view, an on-demand update right after a rebuild reports stale numbers until the view is refreshed. The nightly job refreshes the view before updating.

## Related

- [Homeless Episodes](homeless-episodes.md): the episode and chronic calculations that read the `homeless` and `literally_homeless` flags.
- [Duplicate Client Identification](identify-duplicates.md): merges change the destination client id, which is part of the rebuild hash.
- [HMIS CSV Importer](hmis-csv-importer.md): the import that flags enrollments for rebuild and enqueues rebuild jobs in `post_process`.
- [Background Jobs](background-jobs.md): the full phase order of `RunDailyImportsJob`.
- [Data Sources](data-sources.md): soft deletion of a data source, which the nightly purge follows.
- [Cohorts](cohorts.md): inactivity checks that read the `WarehouseClientsProcessed` cache.
- [Project Type Classification](project-type-classification.md): the project type groupings behind these flags, and how the RRH sub-type changes them.
- [Warehouse building blocks](../../architecture/05-building-blocks/05-2-1-warehouse.md): where HUD reporting's use of service history sits in the architecture.
- [Quality scenario Q-11](../../architecture/10-quality.md): the expected regeneration of service history after a source change.
