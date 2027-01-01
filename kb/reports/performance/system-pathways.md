---
title: System Pathways report
summary: Follows clients from one type of project to the next, and shows how long they stayed and how many reached permanent housing or returned to homelessness.
portals:
  - warehouse
topics:
  - system-pathways
sources:
  - drivers/system_pathways/app/models/system_pathways/report.rb
  - drivers/system_pathways/app/models/system_pathways/chart_base.rb
  - drivers/system_pathways/app/models/system_pathways/pathways_chart.rb
  - drivers/system_pathways/app/models/system_pathways/equity.rb
  - drivers/system_pathways/app/models/system_pathways/time_chart.rb
  - drivers/system_pathways/app/views/system_pathways/warehouse_reports/reports/show.haml
  - drivers/system_pathways/app/views/system_pathways/warehouse_reports/reports/_live_filter.haml
  - drivers/system_pathways/app/views/system_pathways/warehouse_reports/reports/_node_details.haml
  - drivers/system_pathways/app/views/system_pathways/warehouse_reports/reports/_pathways_chart.haml
---

For HUD's measures of length of time homeless, returns and exits, use the [HUD SPM report](../hud/system-performance-measures.md) or [System Performance Measures by Sub-Population](spms-by-sub-population.md). This report counts differently, so the numbers won't match.

## Run the report

Choose the dates, CoCs and projects, then select **Queue Report**. The report runs in the background, and the results are saved. If the data changes later, run it again. [Report filters](../using-reports/report-filters.md) explains how to choose projects.

You see only the reports you ran, unless you have permission to view all reports.

## Who is counted

The report follows clients through street outreach, emergency shelter, safe haven, transitional housing and permanent housing. Clients don't need to have received a service.

[Coordinated entry](../../glossary/coordinated-entry.md) enrollments aren't steps on the path. They are used only to show whether a client took part in coordinated entry.

## How a path is worked out

1. For each type of project, the report uses the client's last enrollment.
2. It follows those enrollments from less housed to more housed. A move back, such as from transitional housing to a shelter, is ignored.
3. The path stops at an enrollment that is still open, or that ended with a [permanent destination](../../glossary/permanent-destination.md).

A client therefore appears at most once in each type of project, even after several stays.

**Returns to Homelessness** counts clients who left for a permanent destination at the end of their path and later entered a homeless project. The report looks only at the projects and dates you chose, so it can't show a return after the end date or to another project.

## Read the details

Below the chart there is a tab for each type of project:

- **Average Days Enrolled**, for projects other than permanent housing, runs from entry to exit, or to the end of the period for clients still enrolled.
- **Average Days Post-Move-In** covers clients in permanent housing who [moved in](../../glossary/move-in-date.md) and have since left.
- **Entering From** and **Exiting To** show the steps before and after. Percentages are of the clients in that type of project.

To compare groups, choose a **Demographic Breakdown** for the charts at the bottom of the page.

## Narrow the results

You can limit a finished report by race, veteran status, household type or involvement in coordinated entry, without running it again. Choose the options, then select **Update View**. For **CE Involved**, **With CE Assessment** means an assessment dated during the period.

## See the clients and download the report

If you have permission to view clients, the counts and **Client Details** link to a list of clients.

To save the report, select **Download Report**, then **PDF**.
