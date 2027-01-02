---
title: Potentially Chronic Clients report
summary: Lists clients who may be experiencing chronic homelessness, based on their enrollment history in the warehouse instead of what they reported at entry.
portals:
  - warehouse
topics:
  - potentially-chronic-report
sources:
  - app/controllers/concerns/chronic.rb
  - app/controllers/warehouse_reports/chronic_controller.rb
  - app/jobs/importing/run_daily_imports_job.rb
  - app/jobs/warehouse_reports/run_chronic_job.rb
  - app/models/filters/chronic.rb
  - app/models/grda_warehouse/tasks/chronically_homeless.rb
  - app/models/grda_warehouse/tasks/dmh_chronically_homeless.rb
  - app/models/grda_warehouse/warehouse_reports/base.rb
  - app/views/warehouse_reports/chronic/_filter.haml
---

This report works from enrollments and services in the warehouse, so it can miss time homeless that wasn't recorded in HMIS. The [HUD Chronic report](hud-chronic.md) uses the homeless history clients reported, so it can miss clients whose answers are missing.

## Who is included

On the date you choose, the client must be enrolled in emergency shelter, safe haven or street outreach, and not be in permanent housing they have moved into. They must also:

- have a [long-term disability](../../glossary/disabling-condition.md) on record
- have been homeless in every one of the previous 12 months, or in at least 12 months of the past three years over four or more episodes

A month counts if it has at least one homeless day. If the client left transitional housing, or permanent housing they had moved into, after 90 days or more, only homelessness since then counts.

### Clients in DMH projects

An organization can be marked **Treated as DMH for chronic calculations**. DMH stands for Department of Mental Health. Clients enrolled in its projects follow a different rule.

## Run the report

1. Choose a **Chronic on Date**. Dates are limited to the days when the warehouse works out who qualifies, by default the 1st and 15th of each month.
2. Set any other filters, then select **Run Report**. You get an email when it's done.

Recent dates are recalculated, so a later run for the same date can give a different result.

| Filter | What it does |
|---|---|
| **Individuals only** | Limits the list to individuals |
| **DMH only** | Includes only clients who qualified under the DMH rule |
| **Received Homeless Service After** | Includes only clients with a shelter, safe haven or outreach [service](../../glossary/day-of-service.md) within the period you choose before the date |

## Read the results

Reports are listed on the page. Select the number of clients to open one.

> [!NOTE]
> This report is not limited by assigned projects.

You see only the reports you ran, unless you have permission to view all reports.
