---
title: Finding and running reports
summary: How to find a report in the warehouse, choose between HUD reports and warehouse reports, run a report and download the results.
portals:
  - warehouse
topics:
  - running-reports
sources:
  - app/controllers/warehouse_reports_controller.rb
  - app/javascript/controllers/list_search_controller.js
  - app/models/grda_warehouse/pii_provider.rb
  - app/models/grda_warehouse/warehouse_reports/report_definition.rb
  - app/models/user.rb
  - app/views/warehouse_reports/index.haml
---

## Find a report

In the menu, go to **Reports**, then **Warehouse Reports**. The page lists the reports you have access to, grouped by category.

- To search, type part of a report's name or description in **Search all reports**.
- To see one group, choose it under **Report Categories**. HUD reports have their own category, and a shortcut in the **Reports** menu.
- **Recently Viewed** has up to seven reports you opened in the past week.
- To keep a report handy, select its heart icon. It's then listed under **Favorites**, and under **Favorite Reports** in the menu.

If a report you need isn't listed, ask an administrator for access. You need permission to view assigned reports, and the report has to be assigned to you.

## HUD reports and warehouse reports

The **Warehouse Reports** page lists two kinds of report:

- **HUD reports** follow HUD's rules for who is counted and how. They include the [Annual Performance Report (APR)](../hud/annual-performance-report.md), the [System Performance Measures (SPMs)](../hud/system-performance-measures.md) and the Longitudinal System Analysis (LSA). Use these for the numbers you submit to HUD. They are all in the **HUD Reports** category.
- **Warehouse reports** are the reports in the other categories. They were designed for this warehouse, for work such as finding clients, checking data and tracking performance. Don't submit their numbers to HUD in place of a HUD report.

## Run a report

Open the report, choose its filters, and select the button below them. Reports work in one of two ways:

- **On the page:** the results appear below or beside the filters. The button is often called **Update View**.
- **In the background:** the report is added to a list of runs, and you open it from there when it's done. The button is often called **Run Report**, or **Queue Report** for HUD reports.

For help choosing filters, see [Report filters](report-filters.md).

## Which clients and projects are included

Most reports cover only the projects you have been given access to report on, so two people can get different results from the same filters. Confidential projects are left out unless you have permission to report on them.

Some reports aren't limited this way. The list marks them with an icon and the note **Report is not limited by assigned projects**.

## Download the results

Many reports have a **Download** or **Download Excel** button. **Name Redacted** in place of a name can mean two things:

- **For some clients:** you can't see their names, for example because they are restricted.
- **For every client in a download:** your installation is set to leave names, Social Security numbers and dates of birth out of some downloads. The names may still show on the page.
