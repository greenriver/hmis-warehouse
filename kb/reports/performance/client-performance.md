---
title: Client Performance report
summary: Shows how many clients were enrolled in, entered and exited your projects during a period, broken down by one characteristic at a time.
portals:
  - warehouse
topics:
  - client-performance-report
sources:
  - app/controllers/performance_dashboards/overview_controller.rb
  - app/models/performance_dashboards/base.rb
  - app/models/performance_dashboards/overview.rb
  - app/models/concerns/performance_dashboard/overview/detail.rb
  - app/models/concerns/performance_dashboard/overview/enrolled.rb
  - app/models/concerns/performance_dashboard/overview/entering.rb
  - app/models/concerns/performance_dashboard/overview/exiting.rb
  - app/models/concerns/performance_dashboard/overview/household.rb
  - app/models/concerns/performance_dashboard/overview/lot_homeless.rb
  - app/models/concerns/performance_dashboard/overview/race.rb
  - app/views/performance_dashboards/overview/index.haml
  - app/views/performance_dashboards/overview/index_pdf.haml
  - app/views/performance_dashboards/overview/xlsx_download.axlsx
---

For a fuller set of tables about the same clients, use [Core Demographics](../client-lists-and-demographics/core-demographics.md) or the [Demographic Summary](../client-lists-and-demographics/demographic-summary.md).

## Run the report

The report opens with the previous calendar year and the homeless [project types](../../glossary/project-type.md). To change them, select **Edit** in the **Select Universe** panel, then **Save & Update**. [Report filters](../using-reports/report-filters.md) explains most of the filters. **Homeless History Lookback** is described below.

To see two periods side by side, choose a **Comparison Period**.

## Who is counted

Each number at the top of the page counts a client once.

| Number | Who it includes |
|---|---|
| **Enrolled** | Clients with an [enrollment](../../glossary/enrollment.md) that matches your filters and was open at any time during the period |
| **Entering** | Clients who entered a matching project and [had a service](../../glossary/day-of-service.md) during the period, with no service in the lookback time before the period started |
| **Exiting** | Clients who exited a matching project and had a service during the period, and have had no service since the period ended |

**Homeless History Lookback** sets how long a client must have been away to count as entering. It starts at two years.

Because of the check for later services, **Exiting** can go down over time. A client who left during the period stops counting if they return.

## Break the numbers down

Choose a characteristic under **Disaggregated By**.

Some of the choices need explaining:

- **Household Type** uses the ages of the people enrolled together, when they entered.
- **Race and Ethnicity** and **Race Overall** put a client with two or more races under Multi-Racial. Hispanic/Latina/o isn't counted as one of those races.
- **LOT Homeless** is the number of days a client was homeless in the last three years, counted back from today. It uses all of the client's history in the warehouse and doesn't change with the dates you choose.

## See the clients behind a number

If you have permission to view clients, the number beside each chart and the bars in it open a list of clients. To save the list, select **Download Excel**. Your installation can be set to leave names and dates of birth out of these files.

## Download the report

Select **Download Report**, then:

- **PDF** for the breakdown you are looking at.
- **Excel** for every breakdown, with counts and percentages.
