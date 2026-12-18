---
sources:
  - drivers/hmis/app/models/hmis/ce/change_marker.rb
  - drivers/hmis/app/models/concerns/hmis/mark_client_as_dirty_behavior.rb
  - drivers/hmis/app/jobs/hmis/ce/process_pools_job.rb
  - drivers/hmis/app/jobs/hmis/ce/process_clients_job.rb
  - drivers/hmis/app/jobs/hmis/ce/self_scheduling_job.rb
  - drivers/hmis/app/models/hmis/ce/match/candidate_pool_builder.rb
  - drivers/hmis/app/models/hmis/ce/referral.rb
  - drivers/hmis/app/models/hmis/project_ce_config.rb
  - drivers/hmis/app/graphql/mutations/ce/mark_units_available.rb
---

# Coordinated Entry (CE) Change Tracking System

The change tracking system for Coordinated Entry (CE) efficiently processes client and housing opportunity updates for eligibility and prioritization.

## System Overview

The change tracking system addresses the performance challenges of full reprocessing by implementing an incremental update mechanism. Instead of re-evaluating all clients and candidate pools whenever data changes, this system identifies only the records that have been modified ("dirty" records) and processes them in batches.

This is achieved through a versioning system managed by the `Hmis::Ce::ChangeMarker` model and two specialized self-scheduling background jobs that continuously process these changes in parallel. Pool maintenance is handled reactively through model callbacks, ensuring the system is always in a consistent state.

### Core Components

- **`Hmis::Ce::ChangeMarker`**: A polymorphic model that tracks the state of other records (currently `GrdaWarehouse::Hud::Client` and `Hmis::Ce::Match::CandidatePool`). It uses `current_version` and `processed_version` to determine if a record is "dirty."
- **`Hmis::Ce::Match::CandidatePoolBuilder`**: A service object that serves as the main component for maintaining candidate pools. It is triggered synchronously by model callbacks and a daily Rake task to create pools and associate them with `UnitGroup`s.
- **`Hmis::Ce::ProcessPoolsJob`**: A self-scheduling job that processes dirty candidate pools on the long-running queue. It is enqueued by the `CandidatePoolBuilder`, the nightly Rake task, and the hourly task when dirty pools exist and no job is pending.
- **`Hmis::Ce::ProcessClientsJob`**: A self-scheduling job that processes dirty clients on the short-running queue for fast updates. It uses non-blocking per-pool locks to coordinate with the pool processor.
- **`Hmis::MarkClientAsDirtyBehavior`**: A concern included in various HUD models to automatically mark a client as dirty whenever their data is saved. Enrollment and Exit changes also mark the other open members of the affected household.
- **`Hmis::Ce::Match::UnitGroupRuleResolver` & `Hmis::Ce::Match::CandidatePoolRepository`**: Service classes used by the builder to resolve rule hierarchies and manage the persistence of candidate pools.

### Event Triggers and Actions

The following table summarizes the key events that trigger actions within the CE system:

| Event/Trigger                                            | Synchronous Actions                                                                                                                                                                                            | Asynchronous Actions (Background Jobs)                                                              |
| -------------------------------------------------------- | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | --------------------------------------------------------------------------------------------------- |
| **Client data is updated** (via API or other tasks)      | The `MarkClientAsDirtyBehavior` concern increments the `current_version` on the client's `ChangeMarker` record.                                                                                                | `ProcessClientsJob` is continuously running and will pick up the dirty marker in its next batch.    |
| **`Rule` or `UnitGroup` is created/updated/destroyed**   | An ActiveRecord callback acquires a lock and runs `CandidatePoolBuilder.call`. The builder creates/updates pools, associates them with unit groups, and marks any newly created pools as dirty.                 | `CandidatePoolBuilder` enqueues `ProcessPoolsJob` to evaluate the newly dirtied pools.              |
| **`markUnitsAvailable` mutation is called**              | A new `Opportunity` is created. | None directly. The associated pool is processed by `ProcessPoolsJob` when it is marked dirty.     |
| **Nightly Cron Task** (`driver:hmis:ce_candidate_pool_builder`) | The Rake task acquires a maintenance lock and runs `CandidatePoolBuilder.call(force_reprocessing: true)`. This rebuilds all pool associations and marks all existing `CandidatePool` records as dirty. | The builder enqueues `ProcessPoolsJob` to re-evaluate all pools. |
| **Hourly Cron Task** (`grda_warehouse:hourly`) | None. | Calls `ensure_running` on `ProcessClientsJob` and `ProcessPoolsJob` to recover a job left locked by a dead worker, or enqueue one when none is pending. |

### Workflow

The following diagram illustrates the flow of data from a user action to final processing:

```mermaid
sequenceDiagram
    participant UserAction as User Action
    participant RailsApp as Rails Application<br>(GraphQL API, Models)
    participant ChangeMarker as Hmis::Ce::ChangeMarker
    participant CandidatePoolBuilder as Hmis::Ce::Match::CandidatePoolBuilder
    participant ProcessPoolsJob as Hmis::Ce::ProcessPoolsJob
    participant ProcessClientsJob as Hmis::Ce::ProcessClientsJob

    alt Client Data Changes
        UserAction->>+RailsApp: Edit/create client data
        RailsApp->>+ChangeMarker: `after_save` on client models<br>bumps version on client's ChangeMarker
        ChangeMarker-->>-RailsApp: Done
        Note right of RailsApp: ProcessClientsJob picks up dirty<br>client in its next continuous run.
    end

    alt Rule or Unit Group Changes
        UserAction->>+RailsApp: Create/Update/Destroy Rule, UnitGroup, or ProjectCeConfig
        RailsApp->>+CandidatePoolBuilder: `after_save`/`after_destroy` callback<br>runs builder synchronously
        CandidatePoolBuilder->>CandidatePoolBuilder: Creates/updates pools & associations
        CandidatePoolBuilder->>+ChangeMarker: Marks new/updated pools as dirty
        ChangeMarker-->>-CandidatePoolBuilder: Done
        CandidatePoolBuilder->>ProcessPoolsJob: Enqueues job for later processing
        Note right of CandidatePoolBuilder: This is a synchronous, blocking call.
    end

    alt Mark Unit Available
        UserAction->>+RailsApp: `markUnitsAvailable` mutation
        RailsApp->>RailsApp: Reads `candidate_pool_id`<br>from UnitGroup
        RailsApp->>RailsApp: Creates new Opportunity
    end

    loop Concurrent Pool Processing
        ProcessPoolsJob->>ProcessPoolsJob: Self-schedules (e.g., every 10 mins)
        ProcessPoolsJob->>+ChangeMarker: Finds dirty pool markers
        ChangeMarker-->>-ProcessPoolsJob: Returns dirty pool markers
        ProcessPoolsJob->>ProcessPoolsJob: Processes dirty pools (evaluates clients)
        ProcessPoolsJob->>+ChangeMarker: Marks processed pools as clean
        ChangeMarker-->>-ProcessPoolsJob: Done
    end

    loop Concurrent Client Processing
        ProcessClientsJob->>ProcessClientsJob: Self-schedules (e.g., every 2 mins)
        ProcessClientsJob->>+ChangeMarker: Finds dirty client markers
        ChangeMarker-->>-ProcessClientsJob: Returns dirty client markers
        ProcessClientsJob->>ProcessClientsJob: Processes dirty clients (adds to pools)
        ProcessClientsJob->>+ChangeMarker: Marks processed clients as clean
        ChangeMarker-->>-ProcessClientsJob: Done
    end
```

### Key Concepts

#### 1. Dirty Tracking and Versioning

A record is considered **dirty** if its `current_version` is greater than its `processed_version` in the `hmis_ce_change_markers` table.

- **`current_version`**: Incremented each time a change occurs on the tracked record.
- **`processed_version`**: Updated to match `current_version` after the processing jobs have finished processing the record.

This ensures that any changes made while a job is running will be picked up in the next processing cycle.

#### 2. Concurrent Processing via Specialized Self-Scheduling Jobs

The CE system uses two specialized jobs that run concurrently for optimal performance:

**`Hmis::Ce::ProcessPoolsJob` (Pool Processing)**
- Runs on the long-running queue with longer intervals (e.g., 10 minutes)
- Handles computationally expensive pool processing operations (evaluating all clients against a pool's rules)
- Uses exclusive advisory locks on individual pools to prevent concurrent access
- When a pool is locked by this job, client processing will skip it gracefully

**`Hmis::Ce::ProcessClientsJob` (Client Processing)**
- Runs on the short-running queue with shorter intervals (e.g., 2 minutes) for fast updates
- Processes client eligibility changes quickly (evaluating a single client against all pools)
- Uses non-blocking advisory locks - skips pools that are busy being processed
- Provides low-latency updates for client-matching scenarios

**Coordination & Safety**
- Both jobs use job-level advisory locks to prevent multiple instances of the same job
- Per-pool advisory locks coordinate access between the two jobs safely
- Both jobs include data integrity safeguards to ensure all records have change markers
- Self-scheduling: jobs re-enqueue themselves with configurable delays after batch completion
- The hourly task calls `ensure_running` (`Hmis::Ce::SelfSchedulingJob`) to keep both chains alive. A worker killed mid-run leaves its delayed job locked until `Delayed::Worker.max_run_time`. `ensure_running` unlocks such a job, so a worker reruns it with its original arguments, when it has been locked longer than a 5-minute grace period and no session holds the job's advisory lock. A run whose DB connection dropped and reconnected no longer holds the lock and can be recovered while still running; the resulting duplicate chain ends the first time two runs overlap.

#### 3. Integration with Application Models

The `Hmis::MarkClientAsDirtyBehavior` concern is the primary mechanism for flagging client changes. It is included in HUD models that, when updated, should trigger a re-evaluation of the client's eligibility

When a record with this concern is saved, an `after_save` callback triggers `Hmis::Ce::ChangeMarker.upsert_or_bump_version`, which either creates a new marker or increments the `current_version` of an existing one.

Household match fields (`household.*`) depend on other clients' records, so a model can override `#ce_affected_household_keys` to return the households its change affects. The open members of those households are marked dirty along with the record's own client. `Hmis::Hud::Enrollment` and `Hmis::Hud::Exit` override it; see [Household Fields](ce-match-engine.md#household-fields-household) for which changes count.

`Hmis::Ce::Match::Rule`, `Hmis::UnitGroup` and `Hmis::ProjectCeConfig` models use `after_*` callbacks to synchronously run the `CandidatePoolBuilder` to ensure pool data is always consistent with the latest rules and configuration.

#### 4. Client Deduplication & Cleanup Integration

The `GrdaWarehouse::Tasks::ClientCleanup` and `IdentifyDuplicates` tasks are responsible for consolidating source client records into a single destination client. After this consolidation, they mark the affected destination clients dirty through `Hmis::Ce::ChangeMarker.mark_destination_clients_dirty`. This is a critical step, as the CE matching process runs against these unified destination client records, not the original source HMIS clients. The method also marks everyone who shares an open household with those clients, because household match fields read each member's destination demographics (such as DOB).

#### 5. Relationship with Daily Full Refresh

The incremental change tracking system works alongside the existing daily full refresh mechanism:

- **Incremental Processing**: The `ProcessPoolsJob` and `ProcessClientsJob` run frequently to process only dirty records, providing near real-time updates with optimal performance through concurrent processing.
- **Daily Full Refresh**: A nightly Rake task runs the `CandidatePoolBuilder` to rebuild all candidate pools and marks them all dirty, serving as a comprehensive backup and catch-all for any missed changes. It is also the only mechanism that picks up time-based changes with no triggering record save, such as a client or household member aging across an age threshold in a rule (`current_age`, `household.youngest_member_age`, `household.oldest_member_age`).

## Gotchas

- **CE is gated.** When `Hmis::Ce.configuration.enabled?` (the `hmis_ce/enabled` app config property) is false, change markers are not written, the jobs raise, and CE mutations raise. Specs must set the property.
- **Pool rebuilds are synchronous.** Callbacks on `Rule`, `UnitGroup`, and `ProjectCeConfig` run `CandidatePoolBuilder` inside `CandidatePool.lock_for_maintenance!` (10-second timeout), so bulk-creating or destroying rules in a loop rebuilds on every save. Updates rebuild only when a rule's logic changes (or, for a unit group, its workflow template). Any new caller of the builder must take the same lock.
- **Write markers through `upsert_or_bump_version` and `mark_processed`.** They sort by trackable id so concurrent writers lock rows in the same order. Plain `create`/`update` can deadlock.
- **The engine matches destination clients.** It evaluates `GrdaWarehouse::Hud::Client` destination records, not `Hmis::Hud::Client`. A client with no destination yet is not matched until `IdentifyDuplicates` runs.
- **One busy pool delays every client.** `ProcessClientsJob` leaves the whole batch dirty if any pool lock was busy, so a long `ProcessPoolsJob` delays all client updates.
- **Some changes are only picked up nightly.** Changing `eligibility_lookback_months` or the eligibility project group changes match results but triggers no rebuild.
- **`candidate_pool_id` can go stale.** `UnitGroup.candidate_pool_id` may remain set after a project stops supporting waitlists; `CandidatePool.active` filters those out.

## Opportunities and referrals

- An `Opportunity` is an available unit. Its project, unit group, and pool are resolved through the unit; those columns on the table are ignored. Don't store or read pool ids or rules per opportunity. Rules live on the unit group.
- A `Referral` snapshots the unit group's effective rules into `assignment_rules` at creation. `resolve_match_rule_fields` reads that snapshot and intentionally bypasses `viewable_by` scopes on the associated data.
- `Referral.viewable_by` is the union of: target-project `can_view_referrals`, own assigned or swimlane steps with `can_view_own_referrals`, and source-project `can_view_outgoing_referral_details`.
- `ProjectCeConfig#receives_direct_referrals_from` restricts which projects may direct-send to a project; empty means any. It stores integer project ids (the setter casts GraphQL ID strings and drops non-numeric values). Disabling direct referrals clears the list.
- `MarkUnitsAvailable` still enforces a legacy `ReferralPosting` count check, for installations running legacy referral postings and CE referrals side by side.
