---
title: State Dashboard report
summary: A public dashboard of homelessness, with a summary, yearly trends, a map and demographics. It replaces the State-Level Homelessness report.
portals:
  - warehouse
topics:
  - state-dashboard-report
sources:
  - drivers/public_reports/app/models/public_reports/report.rb
  - drivers/public_reports/app/models/public_reports/setting.rb
  - drivers/public_reports/app/models/public_reports/state_dashboard.rb
  - drivers/public_reports/app/models/public_reports/state_dashboard/breakdowns.rb
  - drivers/public_reports/app/models/public_reports/state_dashboard/map_data.rb
  - drivers/public_reports/app/models/public_reports/state_dashboard/who_data.rb
  - drivers/public_reports/app/models/public_reports/state_level_homelessness.rb
  - drivers/public_reports/app/views/public_reports/state_dashboard/_breakdown.haml
  - drivers/public_reports/app/views/public_reports/state_dashboard/_town_map.haml
  - drivers/public_reports/app/views/public_reports/warehouse_reports/state_dashboard/show.haml
---

## Who is counted

The dashboard counts people served in emergency shelter (ES), street outreach (SO), safe haven (SH) and transitional housing (TH), within the filters you choose. It includes only projects that the person who runs it can report on. For statewide numbers, that person needs access to every project.

## Choose dates

The dates must span at least one year. They are adjusted to whole months, ending by the last completed month.

## What each section shows

| Section | What it shows |
|---|---|
| **Statewide summary** | Households, people and the share who are unsheltered, for the latest year. Unsheltered means served by street outreach |
| **Trends over time** | People served each year, people entering homelessness for the first time, and people who left for a [permanent destination](../../glossary/permanent-destination.md) |
| **Where is the need?** | A map, by the project's location, not where clients come from |
| **Who is experiencing homelessness?** | Sheltered and unsheltered people, veterans, household types and race. Breakdowns by household type, gender and race include chronic homelessness |

- **Entering** counts people whose first homeless or housing enrollment anywhere in the warehouse began that year, in one of the four project types above.
- **Chronically homeless** means the client met HUD's definition of [chronically homeless](../../glossary/chronic-homelessness.md), based on the answers recorded when they entered the project.
- The map groups rates into ranges, and shows the top of an area's range, not its exact rate.

In **Public Report Configuration**, **Map breakdowns** sets the type of area, and **Overall Population Calculation** compares rates with either the statewide homeless population or the area's census population. Run the report again after changing these.

## How small numbers are hidden

This section covers the State Dashboard only.

- Totals from 1 to 100 are shown as **100 or fewer**, or **Not reported** in the breakdowns.
- Breakdowns leave out the sheltered and unsheltered split when either part is under 11.
- Racial groups of 100 or fewer are combined into **Other or Unknown** in the race chart.
- Many percentages are rounded to the nearest 10% when they cover fewer than 1,000 people.

Small counts can identify people. Check every number in the preview before you [publish the report](publishing-public-reports.md).

## Publish it

The dashboard is published as seven pages, each with its own address and embed code. The one with **raw** in its address is the whole dashboard. The others are single sections.

Publishing the dashboard replaces a State-Level Homelessness report published in the same folder. The addresses stay the same, but copy the new embed code, which adjusts the frame's height to fit the page.

See [Publishing a public report](publishing-public-reports.md).
