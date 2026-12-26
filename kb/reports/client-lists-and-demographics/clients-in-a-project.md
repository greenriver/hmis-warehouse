---
title: Clients in a project for a given date range
summary: A report that lists everyone enrolled in one project at any time during a date range, such as a roster of who was in a shelter last month.
portals:
  - warehouse
topics:
  - clients-in-project-report
sources:
  - app/controllers/warehouse_reports/client_in_project_during_date_range_controller.rb
  - app/views/warehouse_reports/client_in_project_during_date_range/_filter.haml
  - app/views/warehouse_reports/client_in_project_during_date_range/index.haml
  - app/views/warehouse_reports/client_in_project_during_date_range/index.xlsx.axlsx
---

## Run the report

1. Set the **Start** and **End** dates. The report opens with the last complete federal fiscal year, October 1 to September 30.
2. Choose a **Project**. You can choose any project you have access to report on.
3. Select **Update View**.

To get the list in Excel, select **Download**.

## Who is included

A client is listed if their [enrollment](../../glossary/enrollment.md) overlaps the date range by even one day. That includes clients who:

- entered before the range and were still enrolled when it started
- exited on the start date
- entered on the end date
- have no exit date

A client doesn't need a service or a [bed night](../../glossary/bed-night.md) during the range. Someone who stopped coming but was never exited is still listed.

Each client is listed once, even with several enrollments. The report doesn't show entry or exit dates.

## Read the results

**Age** is the client's age today. The two **Days Homeless** columns also run to today, not to the end of your date range. They count days in emergency shelter, safe haven, street outreach and transitional housing at any project, leaving out days when the client was living in permanent housing.

Your installation can be set to hide names and dates of birth in the Excel file.
