---
title: CoC Performance Measurement Dashboard
summary: Compares a CoC's results for a year with an earlier period and with the goals you set, for the whole system and for each project.
portals:
  - warehouse
topics:
  - coc-performance-measurement
sources:
  - drivers/performance_measurement/app/controllers/performance_measurement/warehouse_reports/reports_controller.rb
  - drivers/performance_measurement/app/models/performance_measurement/details.rb
  - drivers/performance_measurement/app/models/performance_measurement/goal.rb
  - drivers/performance_measurement/app/models/performance_measurement/provider_comparison.rb
  - drivers/performance_measurement/app/models/performance_measurement/report.rb
  - drivers/performance_measurement/app/models/performance_measurement/result.rb
  - drivers/performance_measurement/app/models/performance_measurement/result_calculation.rb
  - drivers/performance_measurement/app/models/performance_measurement/equity_analysis/builder.rb
  - drivers/performance_measurement/app/views/performance_measurement/warehouse_reports/goal_configs/edit.haml
  - drivers/performance_measurement/app/views/performance_measurement/warehouse_reports/goal_configs/index.haml
  - drivers/performance_measurement/app/views/performance_measurement/warehouse_reports/goal_configs/_static_spms.haml
  - drivers/performance_measurement/app/views/performance_measurement/warehouse_reports/reports/_form.haml
  - drivers/performance_measurement/app/views/performance_measurement/warehouse_reports/reports/_projects.haml
---

The measures are grouped by whether homelessness is rare, brief and non-recurring.

## Run the report

Choose an end date, a comparison and one CoC, then select **Queue Report**. The report covers the year up to that date. It runs in the background, and the results are saved.

If you can also choose projects, the report covers only those you can report on. [Report filters](../using-reports/report-filters.md) explains how to choose them. If you can't, your installation always runs this report for the whole CoC.

You see only the reports you ran, unless you have permission to view all reports.

## Where the numbers come from

Most measures come from HUD's [System Performance Measures (SPMs)](../hud/system-performance-measures.md), which the report runs for each year. Some are worked out from other warehouse data, including:

| Measure | How it's counted |
|---|---|
| People seen on one night | Clients with a [homeless service](../../glossary/day-of-service.md) on the last Wednesday in January. If someone entered a [PIT count](../../glossary/point-in-time-count.md) for that year with the goals, that number is used instead |
| Unsheltered people | Clients enrolled in street outreach during the year who have a day of service. In projects that record contacts, that means a contact or a bed night. In other projects, every enrolled day counts |
| Bed utilization | Nights spent in beds, compared with the number of beds available. In permanent housing, a bed is in use only from the [move-in date](../../glossary/move-in-date.md) |
| Time to move-in | Days from entry to move-in, only for clients who moved in |

Income measures cover only [CoC-funded](../../glossary/continuum-of-care.md) projects.

## Read the results

Each measure is marked **Passed** or **Failed** against its goal. Some goals are a level to reach, such as a number of days. Others are a change from the comparison period, such as 3% fewer people.

Select **View more details** for the calculation, the results for the whole system and, for many measures, each project. If you have permission to view clients, the numbers under **My Projects** link to a list of clients. **Other Projects** have totals only.

Your installation can also turn on two tabs:

- **Equity Analysis** breaks one measure down by race, ethnicity, age, gender, sex or household type.
- **Provider Comparisons** shows projects of the same type side by side, and can be downloaded as an Excel file.

To save the report, select **Download Report**, then **PDF**. For a very large report, the PDF leaves out the charts for individual projects.

## Set the goals

Goals are set in a separate report, the **CoC Performance Measurement Goal Configurator**, also in the **Performance** group. You need access to it.

The default goal applies to every CoC that doesn't have an active goal of its own. To give a CoC its own, select **Add CoC Specific Goal**. Each CoC has one active goal at a time.

Select a goal to change its targets or to add:

- **PIT Counts**, to use your official count for the night in January.
- **Static SPMs**, to use SPM results from another system for the comparison year. The dates must match the comparison period exactly.
- **Approaching Threshold (%)**, to show near misses in yellow on **Provider Comparisons**. It doesn't apply to goals that are a change from the comparison period.

Results are measured against the goals when a report runs. After you change a goal, run the report again.

To keep a CoC's old targets for its earlier reports, open its own goal, select **Duplicate Goal** and change the copy. The original becomes inactive.

> [!WARNING]
> The settings at the top of the configurator apply to every CoC. When **Always run for full CoC** is on, anyone who can run the report sees results for every project in the CoC, including projects they don't otherwise have access to. Lists of clients still cover only their own projects.
