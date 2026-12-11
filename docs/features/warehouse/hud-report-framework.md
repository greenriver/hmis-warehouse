---
sources:
  - app/models/hud_reports/generator_base.rb
  - app/models/hud_reports/question_base.rb
  - app/models/hud_reports/report_instance.rb
  - app/models/concerns/hud_reports/sub_report_parent.rb
  - drivers/hud_lsa/config/initializers/hud_lsa_feature.rb
  - drivers/hud_data_quality_report/config/initializers/hud_data_quality_report_feature.rb
  - app/models/hud_reports/universe_member.rb
  - app/models/hud_reports/household_context.rb
  - app/models/concerns/hud_report_archival.rb
  - app/controllers/hud_reports/base_controller.rb
  - app/jobs/reporting/hud/run_report_job.rb
---

# HUD Report Framework

The HUD Report Framework generates compliance reports (APR, CAPER, SPM, etc.) from HMIS data. It handles report lifecycle, data aggregation, and result storage. Individual report drivers implement specific business logic and calculations.

## Architecture

The framework relies on three core components:

1.  **Report Instance**: Represents a single report execution. Stores configuration (dates, projects, CoCs) and tracks state.
2.  **Generator**: Orchestrates a specific report type (e.g., `HudApr::Generators::Fy2026::Generator`). Defines report structure and which questions run.
3.  **Question/Measure**: Implements logic for a single report section. Handles data retrieval, calculation, and result formatting.

```mermaid
classDiagram
    class ReportInstance {
        +status
        +start_date
        +end_date
        +results
    }
    class GeneratorBase {
        +queue()
        +run!()
        +questions()
    }
    class QuestionBase {
        +run!()
        +universe()
        +reset_derived_data()
    }
    class ReportCell {
        +question
        +cell_name
        +value
    }
    class UniverseMember {
        +polymorphic_id
        +client_id
    }
    class SnapshotModel {
        +derived_data
    }

    ReportInstance --* GeneratorBase : configures
    GeneratorBase --* QuestionBase : orchestrates
    QuestionBase --o ReportInstance : updates results
    ReportInstance --* ReportCell : contains
    ReportCell --* UniverseMember : has many
    UniverseMember --> SnapshotModel : points to
    ReportCell ..> QuestionBase : references (by name)
```

## Report Structure

### Generators
Generators extend `HudReports::GeneratorBase` and define:
- Report title and fiscal year
- Questions (sections) in the report
- Report-level scopes (e.g., default project types)

### Questions and Measures
Questions (or Measures in SPM) extend `HudReports::QuestionBase`. Each class corresponds to a table or section in the final report. Questions define the data universe, calculate aggregates, and store results in cells (row/column coordinates).

## Data Processing Pipeline

1.  **Initialization**: Create a `ReportInstance` with parameters (date range, project selection)
2.  **Queuing**: Generator queues `Reporting::Hud::RunReportJob`
3.  **Execution**: Job instantiates the Generator and calls `prepare_report`, then iterates through questions, tracking progress via checkpoints
4.  **Preparation** (`prepare_report`): some report generators build `HouseholdContext` records to cache common calculations (chronic inheritance, move-in dates, household type) before any questions run
5.  **Snapshotting**: Some reports may build report-specific snapshots (e.g., `AprClient`, `SpmEnrollment`)
6.  **Aggregation**: Questions filter and aggregate data into report format, linking the cell values to universe member snapshot
7.  **Completion**: Results are saved to `ReportInstance`

## Progress Tracking

The framework tracks report execution progress using checkpoints stored in `HudReports::ReportCheckpoint`.  Checkpoints are created automatically via `ReportInstance#track_progress`

Report duration is calculated from completed checkpoints rather than wall-clock time.

## Data Management & Refinement Layers

The framework uses three distinct layers of data denormalization to balance performance, consistency, and maintenance:

| Layer | Responsibility | Lifecycle | Scope |
| :--- | :--- | :--- | :--- |
| **Service History** | Flattens HUD enrollments into a queryable "daily" span. The base for all reporting. | Persistent (Nightly/On-change) | Global |
| **Household Context** | **Logic Layer**. Pre-computes shared business rules like Chronic Inheritance and Household Typing. | Ephemeral (Per Report Run) | Per report run; optionally copied to sub-reports |
| **Report Snapshots** | **Presentation Layer**. Denormalizes all attributes needed for a specific report (e.g. `AprClient`). | Durable Report | Feature-Specific |

### Pre-computed Logic Layers (Household Context)
To optimize the creation of report snapshots (like `AprClient`), the framework uses `HudReports::HouseholdContext` to pre-compute shared household business rules (e.g. Chronic Inheritance, Move-in Date Inheritance, Household Typing).

Pure business logic lives in `HudReports::HouseholdLogic` (a stateless class), and `HudReports::HouseholdContextBuilder` uses it to populate `HouseholdContext` records during `prepare_report`. FY2026 reports consume these pre-computed values when building their snapshot models, replacing expensive in-memory Ruby loops.

Currently only the SPM uses this mechanism. Other reports (APR, CAPER, DQ, PIT, PATH, LSA, etc.) still compute household attributes inline.

`HouseholdContextBuilder` requires an `enrollment_scope:` parameter. This allows different report types to use different enrollment discovery strategies (e.g., SPM uses a 7-year lookback) while sharing the same context-building logic. Context records are scoped per report run.

### Snapshot Models (Presentation Layer)
Many reports create secondary snapshots that denormalize all attributes needed for a specific report into a single table, optimized for question calculations, UI drill-down, and CSV exports.

Examples:
- **APR/CAPER**: `AprClient` stores age, chronic status, household type, disability flags, income, etc.
- **SPM**: `SpmEnrollment` normalizes enrollment data across project types, including inherited move-in and start-of-homelessness dates

### Universes and Cells
`HudReports::ReportCell` represents a single cell in a report output (e.g., "Question 5, Row 1, Column A") and links to underlying records via `HudReports::UniverseMember`, a polymorphic join model. `UniverseMember` connects cells to snapshot models (`AprClient`, `SpmEnrollment`) and caches PII for drill-down tables in the UI.

## Cell Drilldowns

Cell drilldowns allow users to view individual records behind aggregated report cells. Clicking a cell navigates to a paginated detail view showing the underlying data with optional client search and Excel export.

### Architecture

The drilldown system provides shared infrastructure for consistent behavior across reports:

- **DrilldownContext**: Encapsulates cell parameters, scope building, and display metadata
- **CellDrilldownConcern**: Controller concern providing standardized pagination, search, and export actions
- **CellDetailExportBuilderBase**: Base class for asynchronous Excel exports with PII filtering

Reports implement drilldowns by including the concern and providing report-specific configuration (export class, route helpers, scope preloading).

### Links back to a parent report

A report that runs HUD reports as part of its own run (CoC Mid-Year/End of Year, Project Pass/Fail) can give those reports a breadcrumb back to itself. To add this to another report:

1. Pass `parent_report: self` to `HudReports::ReportInstance.from_filter`.
2. Include `HudReports::SubReportParent`. It provides `sub_report_link`, which returns nil unless the viewer has the report definition (`self.class.url`) and the run in `viewable_by`. The definition check implies `can_view_any_reports?`.
3. Implement private `sub_report_return(hud_report, table:, cell:)`, returning `{ label:, path: }` for the part of the report the HUD report fed. `table` and `cell` are set on a cell drill-down page; link to an element id on that row when the report has one.

`hud_reports/_parent_report_crumb` asks `ReportInstance#parent_report_link` for the breadcrumb. It renders on the shared report page (`hud_reports/_show`), the shared cell drill-down header (`hud_reports/_cell_drilldown_header`, used by APR-family and SPM cells), and the APR, CE APR and CAPER question pages (`hud_apr/questions/result`). The SPM report and measure pages and the HOPWA CAPER question pages need the partial added before their sub-reports show it.

### Search and Export

Drilldowns support optional client search by name, ID, or Personal ID. Snapshot models opt-in by implementing a search interface.

Excel exports run asynchronously via background jobs. Exports batch-process records to avoid memory issues and respect user PII permissions and project access policies.

## Retry and Idempotency

The framework supports retrying failed or partial report runs on an opt-in basis.

### Enabling Retry Support

Reports declare retry support by overriding `supports_idempotent_retry?`:

```ruby
class Generator < ::HudReports::GeneratorBase
  def self.supports_idempotent_retry?
    true  # Enables retry support
  end
end
```

Default: `supports_idempotent_retry?` returns `false` (retries disabled).

### Retry Behavior

**With `supports_idempotent_retry? == true` (e.g., SPM)**:

1. Completed questions are skipped (won't run again)
2. Incomplete/failed questions are reset (cells and universe members deleted before re-running)
3. Shared snapshot data (e.g., `SpmEnrollment`) is reused if already created (via `snapshot_status` check)
4. Checkpoints track individual question execution, making retry progress visible. `ReportInstance#track_progress` automatically skips execution if a successful checkpoint already exists (e.g., 'Preparation' step).

**With `supports_idempotent_retry? == false` (default, e.g., PIT)**:

1. Retries fail immediately if the report was previously started (checked via `started_at` timestamp)
2. Reports using lazy-evaluation or shared universe patterns use this mode
3. Users create a new report instead of retrying

### Architectural Patterns

Reports use several different patterns and are not uniform.

**Eager Snapshot with Retry Support (SPM)**:
- Generator creates snapshot data during `prepare_report`
- Snapshot status prevents recreation on retry
- Measures implement a `::reset_derived_data` class method to remove derived data (e.g., `Return` records) before a question is retried.
- Questions consume the shared snapshot
- Retry-safe: snapshots are isolated and questions are independent

**Lazy Shared Universe without Retry (PIT)**:
- First question populates a shared universe
- Subsequent questions reuse the universe data
- No question-level reset occurs
- Not retry-safe: questions are interdependent
- Retries are blocked when questions have completed

### Interrupted runs

A worker restart interrupts a running report. A generator with `supports_idempotent_retry?` re-raises so the requeued job resumes from its last checkpoint. Any other generator is marked `Failed` and the job is discarded, so the user creates a new report. For the same reason, any run with `started_at` set raises `NonIdempotentRetryError` on re-run, including one cancelled mid-question.

`reset_question` runs only when `supports_idempotent_retry?` is true. Turning the flag on for a lazy-shared-universe generator makes retries delete the universe that later questions depend on.

## Helpful commands
A report instance can be run as follows. Note, can only re-run idempotent reports like this
```ruby
instance = HudReports::ReportInstance.find(instance_id)
generator = HopwaCaper::Generators::Fy2026::Generator
Reporting::Hud::RunReportJob.new.perform(generator.name, instance, email: false)
```

## Access

Each HUD report controller has a `ReportDefinition` keyed by its index url (`hud_reports/aprs`, `hud_reports/spms`, ...). `HudReports::BaseController` is an `ApplicationControllerV2` with one `authorize_with` covering every action. That rule requires `can_view_any_reports?`, then checks the controller's definition (`related_report`) and, when the request names a run, loads it with the scoped `find` (another user's run is a 404) and checks the run's definition with `HudReportPolicy#can_view_definition?`. A question `create` POST with a non-zero report id the user can't see returns 404; the UI always posts 0. The base controller resolves the definition from the generator (`HudReports::GeneratorBase.report_definition_url`, which reads the `Rails.application.config.hud_reports` registry and then `config.hud_report_definition_aliases`). A run finds its definition with `ReportInstance#report_definition_url`, which matches `report_name` against the titles in `config.hud_reports` and `config.hud_report_definition_aliases`. A run whose title is in neither is denied. Both lookups use `GeneratorBase.definition_url_for_helper`. Pages served under a different url than their report (`lsa_hics`, the historic PIT/LSA lists, the legacy SPM index and show pages (`LegacySpmsController`), legacy DQ (`HudDataQualityReport::LegacyDqsController#related_report`), `HudDataQualityReport::DqsController`) override `related_report` to point at the parent report's definition. `HudSpmReport::LegacyResultsController` doesn't override it: it inherits the base lookup, which resolves to the SPM definition through the first generator in `possible_generator_classes`. The past DQ question controller uses the base `related_report`, which finds the definition through `GeneratorBase.report_definition_url` and the alias registry. The past DQ cell controller denies every request before it looks up a definition. Exports check the same definition through `ReportDefinition.url_viewable_by?`.

Subclasses adjust the rule through private hooks. `hud_report_action_permitted?` runs a check before the run loads, so a denial redirects instead of returning 404 (LSA source data download). `report_for_authorization` loads the run; the legacy SPM pages override it to return `nil` because their `params[:id]` isn't a `ReportInstance` id. `hud_report_policy_class` selects the policy for the run's definition check (HOPWA CAPER uses `GrdaWarehouse::AuthPolicies::HopwaCaperReportPolicy`).

See [Warehouse Permissions](warehouse-permissions.md#hud-report-access) for how access is granted and what the HUD role flags still mean.

## Fiscal Years and Drivers

A report year is a sibling namespace, not an edit. Each year (`Fy2024`, `Fy2026`, ...) has its own generator and question classes, and old years stay so historical reports still render and drill down. To add a year, copy the newest runnable year into a new namespace, register it in the driver's feature initializer (`config.hud_reports`), and add it to the controller's `possible_generator_classes` and `available_report_versions`. When a year stops being runnable but its runs should stay viewable, move it from `config.hud_reports` to `config.hud_report_definition_aliases`. Don't edit a shipped year to meet a new HUD spec.

Registration has two halves. The initializer hash gates running (`RunReportJob` and `QuestionBase` raise for unregistered generators); the controller gates the UI. The legacy Data Quality driver registers only aliases, so its reports can be opened but never run. Its retired years have no cell drilldowns, and `HudReports::BaseController` refuses a `create` unless the submitted version is marked `active` in the controller's `available_report_versions`, so only one version of each report can be queued; for any other version the form shows "This report version can no longer be run." in place of the Queue Report button, with a link per active version that opens a new report on that version with the same settings. A spec fails if a controller serves a generator that is in neither registry.

Years differ in how much code survives:
- **Inactive**: listed in the controller as inactive. Question code is intact and would run if queued from a console, but the UI does not offer it and `create` refuses it.
- **Stub**: calculation code deleted. Existing reports open, download, and drill down; nothing runs. Examples are APR/CAPER/CE-APR FY2020 (questions have no `run_question!`), SPM FY2020/2023/2024, HOPWA CAPER FY2024, and HIC FY2022 (`run_question!` raises, and the HIC routes have no `create`; LSA HIC replaces it). Never use a stub as the template for a new year.

Each year's default project types should come from `HudHelper.util` for that year's version (see [HUD Utility Versions](hud-utility-versions.md)). PIT FY2025 and HIC FY2022 still pin `'2024'`; don't copy that.

Snapshot tables are shared across years within a driver: APR-family years all write `HudApr::Fy2020::AprClient`, PATH writes `HudPathReport::Fy2020::PathClient`, and PIT FY2025 subclasses the FY2024 `PitClient`. A column change affects every year's drilldowns, and APR universe members always join `HudApr::Fy2020::AprClient`.

`HudApr.current_generator` and `HudSpmReport.current_generator` derive the year from `HudReports::BaseController#default_report_version`. `HudSpmReport.current_generator` raises for any year other than FY2026, so callers outside the drivers (`longitudinal_spm`, `performance_measurement`) break on a year bump until updated. `ce_performance`, `longitudinal_spm`, and `performance_measurement` sit beside the HUD drivers but don't use `GeneratorBase`; they aren't registered in `config.hud_reports`.

### Driver extensions

Core models don't declare driver associations. Each driver adds an `ActiveSupport::Concern` under `extensions/hud_reports/` and the core model (`UniverseMember`, `ReportInstance`) includes it from a hard-coded list. Adding a driver means editing that include list; nothing else registers the concern. Don't gate report code on `RailsDrivers.loaded`: all drivers always load.

Archival is registered the same way: each generator includes its driver's archival concern as its last line, which calls `HudReportArchival.register_archival_generator`.

## Archival

`rake reports:csv:archive_and_purge_hud_reports` (run by the scheduled `reports:csv:archive_and_purge_eligible`) writes finished reports to CSV and deletes the rows once the grace period (60 days by default) has passed. Restoring re-imports the CSVs and clears `purged_at` only. `archived_at` and the CSVs stay, so a second purge doesn't re-archive.

## Gotchas

- Report type is `ReportInstance#report_name`, the generator's title string (for example "Annual Performance Report - FY 2026"). Renaming `generic_title` or `fiscal_year` orphans existing reports from the history list. Archives store the generator class so they survive a rename; the history list doesn't.
- `report_cells` and `universe_members` have no `dependent:` option. Deleting a report soft-deletes only the instance; cells, members, and snapshot rows stay until archival purge.
- A cell's members must all come from one snapshot table. `ReportCell` joins on the first member's class, so mixing tables gives wrong counts silently.
- Question numbers are checkpoint names. Two questions with the same `QUESTION_NUMBER` collide and one is skipped on retry.
- The manual-run advisory lock counts reports by `report_name`, so two users running the same report year are serialized.
- `HudSpmReport`'s `ReportInstanceExtension` resolves the default report version when it loads at boot, so `spm_enrollments` points at the current year's table regardless of the instance's own year.
- `HouseholdContext` rows are pruned daily by the maintenance job once a report is two weeks old. Re-running an old SPM rebuilds them in `prepare_report`.

## Supported Reports

The framework supports the following HUD reports:
- **APR** (`/app/drivers/hud_apr`)
- **CAPER** (`/app/drivers/hopwa_caper`)
- **Data Quality** (`/app/drivers/hud_data_quality_report`): legacy, kept for past reports. New DQ work goes in `hud_apr`.
- **HIC** (`/app/drivers/hud_hic`): the tabular version only, kept for viewing and downloading past runs. It has no page for running a new report and no drilldown pages. A HIC submission is an LSA run with the HIC scope (see [HUD LSA](hud-lsa-report.md)).
- **LSA** (`/app/drivers/hud_lsa`)
- **PATH** (`/app/drivers/hud_path_report`)
- **PIT** (`/app/drivers/hud_pit`)
- **SPM** (`/app/drivers/hud_spm_report`)


## Related Code

- **Auth Policy:** `app/models/grda_warehouse/auth_policies/hud_report_policy.rb`
