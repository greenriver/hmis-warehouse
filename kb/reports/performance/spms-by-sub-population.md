---
title: System Performance Measures by Sub-Population
summary: Breaks down length of time homeless, returns to homelessness and exits to housing by household type, race, veteran status and other groups.
portals:
  - warehouse
topics:
  - spms-by-sub-population
sources:
  - drivers/homeless_summary_report/app/models/homeless_summary_report/report.rb
  - drivers/homeless_summary_report/app/views/homeless_summary_report/warehouse_reports/reports/_form.haml
  - drivers/homeless_summary_report/app/views/homeless_summary_report/warehouse_reports/reports/_counts_table.haml
  - drivers/homeless_summary_report/app/views/homeless_summary_report/warehouse_reports/reports/_chart.haml
  - drivers/homeless_summary_report/app/views/homeless_summary_report/warehouse_reports/reports/show.haml
  - drivers/homeless_summary_report/app/views/homeless_summary_report/warehouse_reports/reports/show.xlsx.axlsx
  - drivers/homeless_summary_report/app/views/homeless_summary_report/warehouse_reports/reports/show_pdf.haml
---

This report covers three of HUD's System Performance Measures (SPMs): Measures 1, 2 and 7. Use it to compare groups with each other. For the numbers you submit to HUD, use the [HUD SPM report](../hud/system-performance-measures.md).

## Run the report

Choose the dates, CoCs and projects, then select **Queue Report**. The report runs in the background, and the results are saved. If the data changes later, run it again. [Report filters](../using-reports/report-filters.md) explains how to choose projects.

> [!NOTE]
> Include all of the homeless [project types](../../glossary/project-type.md). If you leave some out, returns to homelessness may be missed.

You see only the reports you ran, unless you have permission to view all reports.

## The groups

The report runs the SPMs once for each of these groups:

- **All Clients**
- **Clients in Adult Only Households**
- **Clients in Adult/Child Households**
- **Clients in Child Only Households**
- **Clients in Adult Only Households who are Age 55+**
- **Clients in Adult/Child Households where the Parenting Adult is 18-24**

Each run uses only enrollments in that type of household. A client with enrollments in two types of household can be in both groups. The last group counts only [heads of household](../../glossary/head-of-household.md).

Within each [household type](../../glossary/household-type.md) there are smaller groups, such as race and ethnicity, veterans, and clients who [moved in](../../glossary/move-in-date.md) to rapid re-housing. A client is in a group if it was true of any of their enrollments from two years before the start date to the end date. Clients can be in several groups, so the groups don't add up to the total.

## What the measures show

- **Measure 1** is the average and median number of days people were homeless. Charts marked **Includes approximate start date** also count time before the client entered, back to the date they said their homelessness started.
- **Measure 2** follows clients who left for permanent housing two years before the report period, and shows how many came back. The three time ranges are separate, so a client who returned within 6 months isn't also in the 6 to 12 month range.
- **Measure 7** shows where people went when they left street outreach, other homeless projects and permanent housing. In permanent housing, it also counts the people who stayed housed.

## See the details

The page opens with charts. Select **View details** beside a measure to see its tables, or **Toggle demographics** on a chart to add the smaller groups.

If you have permission to view clients, the numbers under **Client Count** link to a list of clients, which you can save with **Download Excel**.

To save the report, select **Download Report**:

- **PDF** has the charts.
- **Excel** has a sheet for each measure, with every group.
