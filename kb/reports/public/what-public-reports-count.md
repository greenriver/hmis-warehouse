---
title: What the public reports count
summary: Compares the Point-in-Time, Number Homeless, Number Housed, Percent Homeless Comparison and Homeless Populations reports, and says who each one counts.
portals:
  - warehouse
topics:
  - public-report-counts
sources:
  - app/models/filters/criteria/filter_for_range.rb
  - app/models/grda_warehouse/warehouse_reports/outflow_report.rb
  - drivers/public_reports/app/models/public_reports/homeless_count.rb
  - drivers/public_reports/app/models/public_reports/homeless_count_comparison.rb
  - drivers/public_reports/app/models/public_reports/homeless_population.rb
  - drivers/public_reports/app/models/public_reports/number_housed.rb
  - drivers/public_reports/app/models/public_reports/pit_by_month.rb
  - drivers/public_reports/app/models/public_reports/point_in_time.rb
  - drivers/public_reports/app/models/public_reports/report.rb
---

These reports produce charts or a number for a public website. They count only projects that the person who runs the report can report on.

## Choose a report

| Report | What it shows |
|---|---|
| **Point-in-Time** | A line chart of the people served on the last Wednesday of each January in your date range |
| **Point-in-Time by Month** | A line chart with two monthly averages: people homeless per day, and people newly homeless per day |
| **Number Homeless** | One number: the people enrolled during your date range |
| **Number Housed** | One number: the people who left for a [permanent destination](../../glossary/permanent-destination.md), or moved into permanent housing, during your date range |
| **Percent Homeless Comparison** | One percentage: how the number of people enrolled changed from the period of the same length just before |
| **Homeless Populations** | Five pages of charts by quarter |

Number Homeless, Number Housed and Percent Homeless Comparison count each person once. They have no title, so add a heading on your website. In some installations, Number Homeless and Percent Homeless Comparison count only people who also had a [service](../../glossary/day-of-service.md) in the period.

Use **Project Types** and the other filters to narrow who is counted.

## Point-in-Time reports

A client in a night-by-night shelter is counted only on dates with a [bed night](../../glossary/bed-night.md).

These charts come from HMIS records and aren't the official [Point-in-Time count](../../glossary/point-in-time-count.md) that a CoC reports to HUD.

**Newly homeless** uses each client's first enrollment in the warehouse, as the [First Time Homeless report](../client-lists-and-demographics/first-time-homeless.md) does.

## Homeless Populations

This report has five pages, each with its own address:

- **People Experiencing Homelessness:** people served by the homeless project types: emergency shelter, street outreach, safe haven and transitional housing.
- **People Housed:** people in permanent housing who have [moved in](../../glossary/move-in-date.md). If you choose **Project Types**, include permanent housing, or this page has no one to count.
- **Individuals:** people who aren't in a household with both an adult and a child.
- **People in Families:** people in households with at least one adult and one child. It also counts the families.
- **Veterans:** people with [veteran status](../../glossary/veteran-status.md).

The last three pages count only people who were also served by a homeless project type in the quarter.

Use the slider on each page to change the quarter.

## How small counts appear

Some small counts are masked. Small counts can identify people. Check every number in the preview before you [publish the report](publishing-public-reports.md).
