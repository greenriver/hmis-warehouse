---
sources:
  - drivers/continuum_semi_annual_performance/app/models/continuum_semi_annual_performance/report.rb
  - drivers/continuum_semi_annual_performance/app/models/continuum_semi_annual_performance/mid_year_report.rb
  - drivers/continuum_semi_annual_performance/app/models/continuum_semi_annual_performance/end_of_year_report.rb
  - drivers/continuum_semi_annual_performance/app/models/continuum_semi_annual_performance/sub_report_runner.rb
  - drivers/continuum_semi_annual_performance/app/models/continuum_semi_annual_performance/cell_snapshot.rb
  - drivers/continuum_semi_annual_performance/app/models/continuum_semi_annual_performance/row_definitions.rb
  - drivers/continuum_semi_annual_performance/app/models/continuum_semi_annual_performance/approval.rb
  - drivers/continuum_semi_annual_performance/app/models/continuum_semi_annual_performance/document_exports/exports_visible_report.rb
  - drivers/continuum_semi_annual_performance/app/helpers/continuum_semi_annual_performance/reports_helper.rb
  - drivers/continuum_semi_annual_performance/app/controllers/continuum_semi_annual_performance/warehouse_reports/reports_controller.rb
  - drivers/continuum_semi_annual_performance/config/rows.yml
---

# CoC Semi-Annual Performance Reports

The CoC Mid-Year Performance Report and the CoC End of Year Performance Report summarize APR results by project type for one CoC; End of Year also summarizes CE APR results. Both live in `drivers/continuum_semi_annual_performance` as STI subclasses (`ContinuumSemiAnnualPerformance::MidYearReport`, `ContinuumSemiAnnualPerformance::EndOfYearReport`) of `SimpleReports::ReportInstance`, sharing the base class `ContinuumSemiAnnualPerformance::Report`. They appear under "Performance" in the report list.

This doc does not cover the APR and CE APR generators. See [hud-report-framework.md](hud-report-framework.md).

## Naming: Continuum in code, CoC in the UI

Code, paths, routes and tables say `continuum_semi_annual_performance`; the UI says "CoC". The app's inflections treat `CoC` as an acronym, so Rails would route a `coc_*` path to a `CoC*` constant and fail to autoload it.

## What a run does

A user picks one CoC (exactly one is required), a date range, and optionally narrows projects. The pickers (projects, organizations, data sources, project groups, project types) add together and apply only inside that CoC, as `HudFilterBase#effective_project_ids` does for HUD reports. The project type picker offers only the types the report uses (Mid-Year: ES, Homelessness Prevention, SO, RRH; End of Year: every performance reporting type, since any selected project feeds the CE APR) and pre-selects all of them, so an untouched form covers the whole CoC.

`ContinuumSemiAnnualPerformance::Report#run_and_save!` runs from `WarehouseReports::GenericReportJob`:

1. For each project type the report has with at least one project, it builds a `HudReports::ReportInstance` and runs the APR (or the CE APR for the CE tab, keyed `ce_tab` because it is not limited to project type 14). A type with no projects gets no sub-report, no tab and no summary row.
2. Each APR receives only the selected projects of its type. The CE APR receives every selected project, whatever its type, so narrowing the selection narrows CE too.
3. `CellSnapshot` copies the cells the row definitions name into `simple_report_cells`. A cell the generator never wrote counts as `0`.

Sub-reports run as the requesting user, not `User.system_user`. The user owns them and their project visibility and PII policy apply. Projects the user can't see are excluded.

The run fails with `SubReportRunner::CocUnavailable` if the user can no longer use the stored CoC (access changed, CoC deactivated, a saved filter run later).

## Row definitions

The rows each report shows live in `drivers/continuum_semi_annual_performance/config/rows.yml`. Other reports that read HUD sub-report cells call `answer(report, table, cell)` in Ruby, but these reports define about 340 rows across four project types, each type orders them differently, and product checks them line by line against a spec they own, so the rows are kept as data. Use this approach for a new report with a long, spec-driven list of sub-report cells, and the Ruby approach for a report with a few computed metrics.

### Totals that don't use the table's Total row

Some totals add specific cells instead of reading the APR table's own Total row:

- "Total Number of Veterans" is Q25a B2 + B3. The table's Total row (B7) also counts non-veterans.
- "Total Chronically Homeless Persons by Household" is Q26b C2 + D2: households without children plus households with adults and children. Households with only children (column E) and unknown household type (column F) are not included, so the value can be lower than Q26b B2.

## Drill-down links

Each value links to the matching cell of its HUD sub-report. The link shows only when the viewer could open that page: they have the APR (or CE APR) report definition, they own the sub-report or have `can_view_all_hud_reports`, and the sub-report has not been purged.

`SubReportRunner` sets each sub-report's `parent_report` to the CoC report, so the sub-report's pages show a breadcrumb back to the tab it fed. See [Links back to a parent report](hud-report-framework.md#links-back-to-a-parent-report) for the shared pattern and its access check.

## Access and exports

Access follows the standard warehouse report rules in [reports-framework.md](reports-framework.md#registration-and-per-user-access): the report definition must be assigned to the user, and `SimpleReports::ReportInstance.viewable_by` decides whose runs a user sees. The controllers are V2 controllers: they use `authorize_with` (`can_view_any_reports?` plus the report definition) instead of including `WarehouseReportAuthorization`.

Excel and PDF downloads use the `DocumentExport` pipeline described in [reports-framework.md](reports-framework.md#document-exports) and [document-export.md](document-export.md), one tab or the whole report per download.

The summary tab, its PDF and the Excel export (as an "Included Projects" sheet) list the projects each sub-report covered, by project type, with organization and project names masked by the viewer's confidentiality access.

## Approval

Anyone who can view a completed report can approve or unapprove it. The newest `ContinuumSemiAnnualPerformance::Approval` row is the current state, and the page lists the history. Approval has no other effect: no locking, visibility change or notification.

## Archival

Both reports archive like other `SimpleReports` reports; see [reports-framework.md](reports-framework.md#archival).

The linked HUD sub-reports are archived and purged on their own schedule. Once a sub-report is purged its drill-down links disappear and the snapshotted values still show.

Deleting a report soft-deletes it; its HUD sub-reports stay in place.

## Related

- [hud-report-framework.md](hud-report-framework.md): the APR and CE APR generators the sub-reports run.
- [reports-framework.md](reports-framework.md): report registration, access, document exports and archival.
- [document-export.md](document-export.md): how `DocumentExport` jobs and downloads work.
