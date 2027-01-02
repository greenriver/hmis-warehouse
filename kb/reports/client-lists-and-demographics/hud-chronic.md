---
title: HUD Chronic report
summary: Lists clients who meet HUD's criteria for chronic homelessness on a date, based on the homeless history they reported.
portals:
  - warehouse
topics:
  - hud-chronic-report
sources:
  - app/controllers/concerns/hud_chronic.rb
  - app/controllers/warehouse_reports/hud_chronics_controller.rb
  - app/jobs/importing/run_daily_imports_job.rb
  - app/jobs/reporting/run_hud_chronic_job.rb
  - app/jobs/warehouse_reports/run_hud_chronic_job.rb
  - app/models/concerns/hud_chronic_definition.rb
  - app/models/filters/hud_chronic.rb
  - app/models/grda_warehouse/tasks/hud_chronically_homeless.rb
  - app/models/grda_warehouse/warehouse_reports/base.rb
  - app/views/warehouse_reports/hud_chronics/_filter.haml
  - app/views/warehouse_reports/hud_chronics/show.haml
---

HUD considers someone chronically homeless if they have a disability and have been homeless for at least 12 months, either continuously or over four or more occasions in three years. This report checks that against the client's answers to the [prior living situation](../../glossary/prior-living-situation.md) questions.

Despite its name, this is a warehouse report, not one you submit to HUD. [Finding and running reports](../using-reports/finding-and-running-reports.md) explains the difference.

To use recorded enrollments instead, see [Potentially Chronic Clients](potentially-chronic-clients.md).

## Who is included

On the date you choose, the client must:

- be enrolled in emergency shelter, safe haven or street outreach
- not be in permanent housing they have moved into
- have a [long-term disability](../../glossary/disabling-condition.md) on record

Their answers on those open enrollments must also show one of these:

- Homelessness started at least 12 months before.
- They were homeless four or more times in the past three years, for 12 or more months in total. Months since they entered the project are added to the total they reported.

Clients with none of these answers aren't included, however long they have been enrolled. Counts can differ from HUD reports such as the [APR](../hud/annual-performance-report.md) and the Point-in-Time count, which use a separate calculation.

## Run the report

1. Choose a **Chronic on Date**. Dates are limited to the days when the warehouse works out who qualifies, by default the 1st and 15th of each month.
2. Set any other filters, then select **Run Report**. You get an email when it's done, and the report is added to the list on the page.

Recent dates are recalculated, so a later run for the same date can give a different result.

| Filter | What it does |
|---|---|
| **Individuals only** | Limits the list to individuals |
| **Received Homeless Service After** | Includes only clients with a shelter, safe haven or outreach [service](../../glossary/day-of-service.md) within the period you choose before the date |

## Read the results

Select the number of clients to open a report. To save it, select **Download Excel**.

- **Months Homeless in last three years** comes from the client's answers.
- **Chronic trigger** says how the client qualified.

> [!NOTE]
> This report is not limited by assigned projects.

You see only the reports you ran, unless you have permission to view all reports.
