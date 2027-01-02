---
title: Demographic Summary report
summary: Counts clients by age, gender, race and household type, and shows how many are chronically homeless, newly homeless, unsheltered, exiting or returning.
portals:
  - warehouse
topics:
  - demographic-summary-report
sources:
  - drivers/core_demographics_report/app/models/core_demographics_report/chronic_calculations.rb
  - drivers/core_demographics_report/app/models/core_demographics_report/demographic_summary/report.rb
  - drivers/core_demographics_report/app/models/core_demographics_report/first_time_calculations.rb
  - drivers/core_demographics_report/app/models/core_demographics_report/high_acuity_calculations.rb
  - drivers/core_demographics_report/app/models/core_demographics_report/outcome_calculations.rb
  - drivers/core_demographics_report/app/models/core_demographics_report/report_concern.rb
  - drivers/core_demographics_report/app/models/core_demographics_report/unsheltered_calculations.rb
---

The age, gender, sex, race, ethnicity and household type tables work the same way as in [Core Demographics](core-demographics.md), which explains how clients and households are counted. For disabilities, domestic violence or prior living situations, use that report.

## Run the report

The report opens with the previous calendar year and the homeless [project types](../../glossary/project-type.md). To change them, select **Edit** in the **Select Universe** panel, then **Save & Update**.

Two filters are specific to this report:

| Filter | What it does |
|---|---|
| **Homeless History Lookback** | How long a client must have been away to count as newly entering homelessness. It starts at two years |
| **Mask Small Populations?** | Rounds counts up so that small groups can't be identified |

[Report filters](../using-reports/report-filters.md) explains the others.

### Hide small numbers

When you turn on **Mask Small Populations?**, counts from 1 to 100 are rounded up to 25, 50, 75 or 100. Higher counts are rounded up to the next 10. Zero stays zero. The links to lists of clients are also removed.

Rounded counts may not add up, and percentages are worked out from the rounded numbers.

## What each section counts

- **Chronic at Entry**: clients who met HUD's definition of [chronically homeless](../../glossary/chronic-homelessness.md), based on the answers recorded when they entered a project.
- **High Acuity**: clients who aren't counted as chronic, but have two or more long-term [disabling conditions](../../glossary/disabling-condition.md) recorded on one enrollment.
- **Unsheltered and Active in Street Outreach**: clients enrolled in street outreach who had a contact during the period. Your installation can be set to count one contact for the whole month. **Population by Project Type** must include street outreach.
- **Newly Entering Homelessness**: clients who entered one of your chosen projects during the period, with no [homeless service](../../glossary/day-of-service.md) in the lookback time before the period started.
- **Outcomes**: length of stay, exits and returns.

> [!NOTE]
> Newly entering homelessness and returns are based on the projects and clients that match your filters. To find clients whose first homeless or housing enrollment in the warehouse began during the period, use the [First Time Homeless report](first-time-homeless.md).

## Outcomes

- **Average Length of Stay in Homeless System** is the average number of days with a homeless service.
- **Exits** are grouped by destination. Each client who exited during the period is counted once, and percentages are of the clients who exited.
- **Returns to Selected Universe** counts clients who entered during the period after a break in homeless services.

## Download the report

Select **Download Report**, then **PDF** or **Excel**. If you chose two or more CoCs, the Excel file also has columns for each one.
