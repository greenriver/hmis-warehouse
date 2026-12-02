---
sources:
  - app/models/grda_warehouse/auth_policies/base_policy.rb
  - app/models/grda_warehouse/auth_policies/user_acl_context.rb
  - app/models/grda_warehouse/auth_policies/user_legacy_context.rb
  - app/models/grda_warehouse/auth_policies/organization_policy.rb
  - app/models/grda_warehouse/auth_policies/hud_report_policy.rb
  - app/models/hud_reports/report_instance.rb
  - app/models/grda_warehouse/auth_policies/hopwa_caper_report_policy.rb
  - app/models/grda_warehouse/auth_policies/hmis_data_quality_tool_report_policy.rb
  - app/controllers/hud_reports/base_controller.rb
  - app/models/grda_warehouse/auth_policies/cohort_pii_policy.rb
  - app/models/grda_warehouse/auth_policies/cohort_policy.rb
  - app/models/grda_warehouse/pii_provider.rb
  - app/controllers/concerns/controller_authorization_v2.rb
---

# Warehouse Auth Policies

Warehouse Auth Policies contain the business rules for determining user access to warehouse resources such as clients, projects, and data sources.

## Overview

The authorization system decouples permission checks from the underlying data models and the specific authentication mechanism (Legacy Role-based or ACL-based). Policies are initialized with a context object that resolves permissions for the current user.

## Architecture

The system consists of four main components:

- **Entry Point**: `User#policy_for(resource)` or `User#reporting_policy_for_project(project_id)` are the primary ways to obtain a policy.
- **Context Objects**: `UserAclContext` and `UserLegacyContext` encapsulate permission lookups. They provide a common interface for policies to query permissions without knowing how they are stored or resolved.
- **Context Loaders**: objects owned by the context that load and cache the data policies need, so checking many records doesn't cause N+1 queries. `ClientRoiLoader` reads `ClientRoiAuthorization.visible_in_cocs`; see [Client ROI and Consent](client-roi-and-consent.md).
- **Policies**: Concrete classes inheriting from `BasePolicy` that define domain-specific authorization logic.

### Relationship Diagram

```mermaid
graph TD
    User -->|policy_for| Policy
    Policy -->|queries| Context
    Context -->|resolves| ACLs[ACL System]
    Context -->|resolves| Legacy[Legacy System]
    Context -->|uses| Loaders[Context Loaders]
    Loaders -->|optimizes| DB[(Database)]
    Policy -->|validates| Resource
```

## Policy Implementation

Policies are located in `app/models/grda_warehouse/auth_policies/`.

- `BasePolicy`: Abstract base class providing common initialization and validation helpers.
- **Resource Policies**: for warehouse resources (e.g., `ProjectPolicy`, `OrganizationPolicy`, `SourceClientPolicy`, `DataSourcePolicy`).
- **Specialized Policies**: optimized for controlling access to sensitive data in reporting contexts (e.g., `ProjectPiiPolicy`).

### Context differences

Both contexts expose the same methods, so policies don't branch on user type. Two exceptions and one trap:

- `SourceClientPolicy` is the one policy that reads legacy-only data (window data sources).
- An organization is reached through a Collection (or legacy access group) that includes the organization or its data source. A group that includes only one of its projects does not reach it.
- `OrganizationPolicy#can_edit_contacts?` and `ProjectPolicy#can_edit_contacts?` both map to `can_view_imports` on the record.

### Adding a policy for a new resource type

1. Subclass `GrdaWarehouse::AuthPolicies::BasePolicy` and override `validate_resource!` with `ensure_arg_type!`.
2. Map permission symbols to predicate names and define each from the context's `resource_permissions`, as `ProjectPolicy` does.
3. Add `policy_class` to the model. `user.policy_for(record)` raises `ArgumentError` for a model without it, unless the caller passes `policy_class:`.
4. In the controller, use `authorize_with` (see [Controller authorization](warehouse-permissions.md#controller-authorization)).
5. Spec with a user on each `permission_context`.

A policy for a subset of a model's records (`HopwaCaperReportPolicy`) is obtained with `policy_for(record, policy_class:)`. The memo key includes `policy_class`, and `validate_resource!` rejects records outside the subset.

`HudReportPolicy#can_view?` is `can_view_definition?` (the run's definition, from `ReportInstance#report_definition_url`, is viewable) and `run_visible?` (the run is in `ReportInstance.viewable_by(user)`). `HmisDataQualityToolReportPolicy` overrides both halves with the tool's own definition and `visible_to`.

Get policies from `user.policy_for` and `user.policy_context`, which are memoized for the request. Don't construct a context per check.

### Controller authorization gotchas

`authorize_with` blocks run as `before_action`s in controller instance scope, so any instance variable they read must be set by an earlier `before_action` (for example `set_project`).

When an action loads its record in the action body, or a subclass re-declares the loader `before_action` (Rails moves it to the end of the chain), the `authorize_with` block can't rely on the loader having run. Load the record in a memoized method that the block calls. `HudReports::BaseController#report_for_authorization` is the example. An `authorize_with` block must return `true` or `false`; coerce predicates that can return `nil`.

## Usage

Policies are typically invoked through the `User` model.

```ruby
# Get a policy for a specific project
policy = current_user.policy_for(@project)
policy.can_view?
policy.can_edit?

# Get a PII policy for reporting
pii_policy = current_user.reporting_policy_for_project(project_id)
pii_policy.can_view_full_ssn?
```

### Client feature permissions

Client features are authorized per client through the destination client policy:

- `policy.can_view_history_calendar?` requires `can_view_clients` (or ROI view access) and `can_view_client_history_calendar` from a role that covers one of the client's projects.
- `policy.can_generate_homeless_verification_pdfs?` requires everything `can_view_history_calendar?` requires, plus `can_generate_homeless_verification_pdfs`. The PDF contains the client's history, so the PDF permission alone is not enough.
- `GrdaWarehouse::ClientFile.visible_by?(user, client:)` uses the same predicate to decide whether a generated verification PDF appears on the client's Files tab.
- `policy.can_mark_restricted?` requires `can_mark_clients_as_restricted`. It is client-level and delegated to source clients like the PII permissions. Restriction does not affect it, so the marking user can always unrestrict.

A role that grants these permissions on a project the client is not enrolled in does not grant them for that client.

### Preloading

Before checking policies, PII, or restriction across a list of clients, call `preload_client_dependencies` once with the list. It accepts source or destination ids, widens them to each whole warehouse identity, and loads everything a client policy or PII check reads in a small, fixed number of queries.

```ruby
context = current_user.policy_context
context.preload_client_dependencies(client_ids)
```

For project-keyed report rows, where there's no client list, use `preload_project_dependencies(project_ids)`.

Single-client pages such as the client dashboard need no preload; `DestinationClientPolicy` preloads its own client.

When a context falls back to one-at-a-time lookups for more than a handful of distinct clients, it raises in development and test and sends a Sentry warning in staging and production. The fix is a preload where the list is loaded, not a higher threshold.

## Cohort policy

`CohortPolicy` answers per-cohort permission questions, from `context.cohort_role_permissions(cohort_id)`. Obtain it with `user.policy_for(cohort)`, or `cohort_policy` in a controller that includes `CohortAuthorization`.

- `can_view?` matches the defaults of `Cohort.viewable_by`: any viewable or editable permission on the cohort.
- `can_configure?` is `can_configure_cohorts` on the cohort. It does not imply `can_view?`.
- Every other predicate (`can_add_clients?`, `can_download?`, `can_edit_columns?` and so on) requires `can_view?` as well as the permission. `can_update_data?` and `can_edit_clients?` combine manage-data, participate and manage-inactive as the controllers need.

`can_create_cohorts` is not per cohort and is read from the user. See [Cohorts](./cohorts.md#permissions--access).

## Project Groups and Confidential Projects

Seeing a project group doesn't grant access to its projects: a report run on a group covers only the group's projects the user can already report on. Access to a group's projects comes from a separate `ProjectAccessGroup` grant. Project group membership and cohort automation use system filters that skip visibility checks, so confidential projects picked into a group reach the cohorts maintained from it. See [Project Groups](./project-groups.md) for how membership is resolved and how groups, confidential projects, and cohorts interact.

`Project.viewable_by` leaves confidential projects out unless the user has `can_report_on_confidential_projects`. The system user doesn't have that permission, so report filters run as the system user leave confidential projects out, including ones listed directly by ID.

## PII Provider Instantiation

`GrdaWarehouse::PiiProvider` is built a few different ways depending on whether a policy already exists and whether restriction still needs to be applied.

`Client#pii_provider(user:)` is the standard entry point for a single client shown on its own (e.g. the client dashboard). It resolves the user's policy for the client and applies restriction.

```ruby
pii = client.pii_provider(user: current_user)
```

`Client#project_pii_provider` is the entry point for project-scoped reporting, where `User#reporting_policy_for_project` has already applied restriction.

```ruby
pii = client.project_pii_provider(project: project, user: current_user, mode: :browse)
```

Build the provider yourself, wrapping the policy with `PiiProvider.restrict`, when the policy doesn't come from resolving the user against the client — for example a cohort or bulk report that applies one policy to every row.

```ruby
policy = GrdaWarehouse::PiiProvider.restrict(
  GrdaWarehouse::AuthPolicies::CohortPiiPolicy.new(user: current_user),
  restricted: current_user.policy_context.client_restricted?(client_id),
)
pii = GrdaWarehouse::PiiProvider.new(client, policy: policy)
```

HUD report drilldowns and exports render the report's own snapshotted client rows rather than a live `Client`. They get a policy from `User#reporting_policy_for_project` and pass it to the row's `#display_value`, which redacts per column without building a provider.

```ruby
pii_policy = current_user.reporting_policy_for_project(project_id: client.project_id, client_id: client.destination_client_id_for_pii)
client.display_value(:first_name, pii_policy: pii_policy)
```

When there's no client record at all (plucked columns or a hash row), use `GrdaWarehouse::PiiProvider.from_attributes(policy:, ...)` so the same policy-driven redaction applies.

## PII Redaction

`GrdaWarehouse::PiiProvider` mediates display of a client's name, SSN, DOB, photo, and HIV status. It takes any policy object that answers the `can_view_*?` PII questions and asks them before showing each value. The client dashboard, HUD report drilldowns and exports, cohort grids, and most warehouse reports display PII through it.

PII policies are duck-typed: anything answering the `can_view_*?` questions works. `CohortPiiPolicy` allows everything except the full SSN, which follows `user.can_view_full_ssn?`. In `HudReportPolicy`, only `can_view_checkpoints?` reads `user.can_*?` flags directly, because report instances have no Collection relationship; don't copy that for resources that do. PII policies decide display, not query scope: use `Model.viewable_by(user)` to limit which records load.

`PiiProvider#ssn` returns `nil` for a blank value, `Redacted` when a value exists but the policy denies it, and a masked or full string otherwise. `#dob` returns `nil` both when the value is blank and when the policy denies it, so presence checks can't tell a redacted DOB from an empty one.

The masked SSN (`XXX-XX-1234`) is a separate permission from the full SSN. Every policy allows it except a restricted client's: restriction means no SSN at all, matching HMIS.

### Client restriction

Three states hide a client's PII in the warehouse:

- An HMIS source client marked restricted in HMIS (see [HMIS Restricted Records](../hmis/hmis-restricted-records.md)).
- A destination client marked restricted in the warehouse by a user with `can_mark_clients_as_restricted` (`DestinationClientRestriction`, stored as an `Hmis::RestrictedRecord` on the destination id).
- A client whose warehouse identity has aged out under [Client Data Retention](client-data-retention.md).

Retention-inactive clients are hidden from every warehouse user, regardless of role or permissions. Restricted clients (HMIS or warehouse) are hidden from every user except one who holds `can_view_restricted_clients` at a project where any source client in the identity is or was enrolled. That user sees the client as if it were unrestricted, everywhere a user is known: the dashboard, reports and their drilldowns and downloads, cohorts, name and SSN search, and HMIS CSV exports they run. Their other PII permissions still decide which of the name, SSN, DOB, photo, and HIV status they see, and the Restricted badge still shows. The permission mirrors the HMIS permission of the same name, but it applies across the whole warehouse identity rather than one HMIS client.

- An ACL user holds it at the projects reached by an AccessControl whose role grants it. A legacy user holds it at the projects in any of their access groups when one of their legacy roles grants it.
- `UserBaseContext#restricted_client_project_ids` is the one definition of those projects. `client_restricted?` and `HiddenClients.not_hidden(column, user:)` both read it, and a spec pins the two equal.
- It never overrides a retention mark, including on a client that is also restricted.
- Places with no user, such as system jobs, an export with no user, and `analytics.client_piis`, still hide every restricted client.

`can_mark_clients_as_restricted` marks and unmarks a client. It never grants viewing, so a user with it alone sees the same redacted PII as everyone else while the client is restricted, with one exception: the removal confirmation shows the last name the user would see once the warehouse row is gone, subject to their name permission, an HMIS restriction they can't view, and an inactive identity. The name lets the user confirm they are unrestricting the right client, and it is a name they will see anyway once the restriction is removed. `current_user.policy_context.client_restricted?(client_id)` answers for all states and for the user. Visibility returns when every restriction on the identity is removed, or when the identity has new activity and the next retention run clears it. The warehouse removes only its own destination row. HMIS rows are removed in HMIS.

Restriction applies to the whole warehouse identity. HMIS restriction is limited to a single data source on the HMIS front end, but in the warehouse a restriction on any source client hides the destination and every other source merged into it.

Warehouse restrictions reuse `hmis_restricted_records` and its HMIS classes. The row's `restrictable_type` is `Hmis::Hud::Client` and its `created_by` is an `Hmis::User`, which read the same rows as `GrdaWarehouse::Hud::Client` and `User`. Every reader of the table matches on the `Hmis::Hud::Client` type string, including `GrdaWarehouse::HiddenClients` (redaction and search exclusion) and the `analytics.client_piis` view. A separate warehouse model or type string would mean updating each of them, and PaperTrail history would split across two item types. The HMIS driver's models load whether or not `ENABLE_HMIS_API` is set, so this works with HMIS disabled. Convert a `User` with `Hmis::User.find(user.id)`, not `as_hmis_user`, which returns nil when HMIS is disabled.

Merges and splits:

- Warehouse merges (`merge_from`) and HMIS client merges (`Hmis::MergeClientsJob`) carry a warehouse restriction to the surviving destination.
- Both merges remove the restriction row from a merged-away destination that has no sources left. A destination that keeps other sources keeps its row.
- When a restriction needs to carry over and the kept client has no warehouse destination yet, the HMIS merge links it first (`IdentifyDuplicates#ensure_source_client_linked!`) and fails only if that cannot be done. Linking waits only a few seconds for the `identify_duplicates` lock, so while a full IdentifyDuplicates run holds it the merge fails and must be retried after the run finishes. This is a known gap.
- A warehouse merge into a client outside a destination data source fails and rolls back when the merged-away destination is restricted.
- Undoing an HMIS merge (`Hmis::UndoMergeClientsJob`) does not move a warehouse restriction back. This is a known gap. The retained destination stays restricted, and the restored client is unrestricted if duplicate identification puts it under a different destination.
- A split keeps a warehouse restriction on both sides.
- A split carries only warehouse rows. An HMIS restriction stays with its source client, so the side without that source becomes visible.

Restriction changes record the acting user as the PaperTrail `whodunnit` when no request has set one, so changes made by merge jobs are attributed on the audit page.

The client audit page's Restriction History lists versions on the destination's own id and its current sources' ids. After a merge, the survivor's history starts with the carried restriction; the merged-away destination's history, including the removal of its row, is not shown. Rows on the destination are labeled Warehouse and rows on a source are labeled HMIS.

Both the client audit page and a user's audit page (`admin/audits`) show `Name Redacted` in place of the name logged in an access-history title when the client is restricted at view time, since titles are stored at visit time. The user's audit page finds the client from the logged path and preloads restriction for the page (`ActivityLog#client_id_from_path`, `#display_title`).

Hidden status is looked up a page of clients at a time, never loaded whole, so code that checks restriction for a list of clients must preload first (see [Preloading](#preloading)).

The answer is a snapshot for the life of a request or job. A client restricted or marked inactive while a long-running export is in progress stays visible in that export.

Fragment caches that render a client's PII must include `client_restricted?(client_id)` in their cache key, so restricting or marking a client busts that client's fragments.

### Search

Hidden clients are excluded from every warehouse-side client search by name or SSN. Search by DOB and lookup by exact warehouse id or PersonalID still find them: restriction blocks PII display and search by PII, not access to the record.

New search code that matches on name or SSN should go through `Client.text_search`, or add `GrdaWarehouse::HiddenClients.not_hidden(column, user: current_user)` to its query. HMIS front-end search has its own restriction handling (see [HMIS Restricted Records](../hmis/hmis-restricted-records.md)) and is not affected. That includes the HMIS CE client search (`Hmis::Ce::ClientProxy`), which calls `text_search` with no warehouse user.

Pass `user:` to limit results to `Client.searchable_to(user)`. `text_search` checks visibility against its matches only, because building a user's whole searchable set takes seconds for users who can see most clients. `user:` also keeps restricted clients the user can view in the results. A caller that must not add the `searchable_to` filter passes `restricted_viewer:` instead: the cohort and chronic name filters, the service register searches, and `full_text_search` through `search_setup(scope_args:)`. `strict_search`, `potential_matches`, and HUD drilldown search (`ReportClientBase.search_clients(user:)`, given the viewer by `DrilldownContext#apply_search_query!`) take the viewer the same way. Without a viewer, every search excludes every hidden client. The `can_view_restricted_clients` probe in `not_hidden` ends each subquery in `OFFSET 0`, so Postgres runs it per candidate row and doesn't hash every enrollment at the user's projects.

### OP Analytics and Superset `analytics.client_piis`

The `analytics.client_piis` view redacts name and SSN for the same hidden clients, computed in SQL. DOB is not redacted so that the transformations can calculate age. The view has no notion of the viewing user, so `can_view_restricted_clients` does not apply to it. Row-level security in the `superset-sync` repository governs which clients a given Superset user can query.

### HMIS CSV Export

HMIS CSV exports redact hidden clients in `Client.csv`: `FirstName`, `MiddleName`, `LastName`, and `NameSuffix` are replaced with the redacted placeholder, and `SSN` is blanked with `SSNDataQuality` set to 99 so the file still imports. `DOB` is left untouched, matching `analytics.client_piis`. Restricted clients the export's user can view under `can_view_restricted_clients` are not redacted. An export with no user, and every user for an inactive client, gets the redacted rows. Redaction is decided once, for the user who ran the export, and the file doesn't change for whoever downloads it. A user with `can_view_all_reports` can download another user's export from the HMIS export list, and a recurring export with S3 configured uploads the file, so restricted clients the creator could view reach both unredacted. This is intended. The transform finds the hidden ids for the whole export in one query, then checks only those against the user's policy context, so rows still cost no queries.

Hashed and faked exports are **not** redacted. A hash of a restricted client's name or SSN is already irreversible, and a faked value can't be reversed without access to the database that holds the real PII, so redacting either would add no protection.

### Known limitations

Redaction only covers code that goes through `PiiProvider` or the `reporting_policy_for_*` methods. These still show a hidden client's real PII:

- CSG Engage state submission — a product decision on how, or whether, to redact there is pending.
- Ad hoc upload review, for rows that haven't been matched — staff need the real name, SSN, and DOB to match a row by hand. The possible matches listed for those rows (warehouse clients sharing the row's name, SSN, or DOB) also show their real name and id.
- Aggregate HIV-status permission checks in reports and filters — they gate counts, not a named client's row. The per-client disability views and CAS readiness forms do honor restriction.
- The CAS non-HMIS clients report — its rows come from a CAS import and aren't linked to a warehouse client yet, so there's no restriction to check.
- HOPWA CAPER drilldowns — by design, restricted clients' rows keep HIV status and other client-level fields; only identifiers, links, name, and date of birth are redacted (see [HOPWA CAPER access and drilldowns](hopwa-caper.md#access-and-drilldowns)).

### Report detail rows

Two conventions cover restriction-aware PII in report detail views, chosen by row shape:

- **Array rows aligned to a header list**: `WarehouseReports::PiiDetailRows#redact_pii_in_row` redacts the name, DOB, and SSN columns, given the position of the warehouse client id in the row. Pass `project_id:` when the row belongs to a project, so the viewer's project PII permissions apply; without it, browse mode shows all PII.
- **Per-row report models** (a report's own client or enrollment record): a `detail_value(key, user:, mode:)` method returns the redacted value for PII keys and the raw attribute otherwise.
