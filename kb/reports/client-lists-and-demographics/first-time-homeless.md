---
title: First Time Homeless report
summary: Lists clients whose first homeless or housing enrollment in the warehouse began during a date range, meaning they are new to the system.
portals:
  - warehouse
topics:
  - first-time-homeless-report
sources:
  - app/controllers/concerns/client_detail_reports.rb
  - app/controllers/warehouse_reports/first_time_homeless_controller.rb
  - app/models/grda_warehouse/tasks/earliest_residential_service.rb
  - app/views/warehouse_reports/client_details/_filter_fields.haml
  - app/views/warehouse_reports/first_time_homeless/index.haml
---

## What counts as first time

Each client has one first [enrollment](../../glossary/enrollment.md): their earliest one with a [day of service](../../glossary/day-of-service.md) in emergency shelter, transitional housing, safe haven, street outreach or permanent housing. The warehouse looks for it across the whole installation, however far back the data goes.

A client is listed when that enrollment:

- began during your date range
- is in one of the project types you chose
- is at a project you have access to report on

This means that:

- A client who comes back after years away isn't listed again.
- A client whose first enrollment was at a project you can't report on isn't listed.

> [!NOTE]
> The [HUD System Performance Measures](../hud/system-performance-measures.md) count first-time homelessness differently. Measure 5 looks back only 24 months, so its counts can differ from this report.

## Run the report

1. Set **Start date** and **End Date**. The report opens with the previous calendar year.
2. Choose **Project Types**. The report opens with all four: emergency shelter, transitional housing, safe haven and street outreach.
3. Set any other filters, then select **Update View**.

[Report filters](../using-reports/report-filters.md) explains the filters that this report shares with others.

## Read the results

- The project type, project and organization are from the client's first enrollment.
- **Age at entry** is the client's age then.
- The chart covers the past year.

**Download** gives you the full list in Excel, with each client's race and [warehouse ID](../../glossary/warehouse-client.md) added.
