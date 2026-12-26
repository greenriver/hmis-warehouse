---
title: Project Pass/Fail report
summary: Checks projects against set limits for bed and unit utilization, data errors, and how quickly enrollments are entered.
portals:
  - warehouse
topics:
  - project-pass-fail-report
sources:
  - app/views/admin/configs/_reporting_options.haml
  - drivers/project_pass_fail/app/controllers/project_pass_fail/warehouse_reports/project_controller.rb
  - drivers/project_pass_fail/app/controllers/project_pass_fail/warehouse_reports/project_pass_fail_controller.rb
  - drivers/project_pass_fail/app/models/project_pass_fail/client.rb
  - drivers/project_pass_fail/app/models/project_pass_fail/project.rb
  - drivers/project_pass_fail/app/models/project_pass_fail/project_pass_fail.rb
  - drivers/project_pass_fail/app/views/project_pass_fail/warehouse_reports/project/show.haml
  - drivers/project_pass_fail/app/views/project_pass_fail/warehouse_reports/project_pass_fail/_filter.haml
  - drivers/project_pass_fail/app/views/project_pass_fail/warehouse_reports/project_pass_fail/_project_detail.haml
  - drivers/project_pass_fail/app/views/project_pass_fail/warehouse_reports/project_pass_fail/_project_summary.haml
  - drivers/project_pass_fail/app/views/project_pass_fail/warehouse_reports/project_pass_fail/_show.haml
---

For more detail about a project, including its outcomes, use the [Project Data Quality report](project-data-quality.md).

## Run the report

In the list of reports, this one is called **Project Pass Fail**.

1. Choose the dates.
2. Choose projects by data source, organization, project or [project group](../../glossary/project-group.md). These choices add up. If you choose an organization and a project from another one, the report covers both. The report includes only projects you have access to report on.
3. Select **Queue Report**.

The form starts with the choices from your last report. The new report runs in the background, and you get an email when it's done. To open it, select its status in the list.

You see only the reports you ran, unless you have permission to view all reports.

## Read the results

The thresholds used are at the top of the report. For each project, a green result passed and a red one failed.

| Check | What it measures | Passes when |
|---|---|---|
| **Bed Utilization Rate** | [Days of service](../../glossary/day-of-service.md), compared with the beds available over the whole period | It's between the minimum and maximum thresholds |
| **Unit Utilization Rate** | The same, using [heads of household](../../glossary/head-of-household.md) and units | It's between the minimum and maximum thresholds |
| **All Universal Data Element Error Rates Within Threshold?** | Error rates for items such as name, Social Security number, date of birth and race | No item is over the error threshold |
| **Average Days to Enter Enrollments** | Days from a client's entry to when the enrollment was added, for clients who entered in the period | It's no higher than the timeliness threshold |

Beds and units come from the project's inventory records.

If the report covers more than one project, **Overall** shows the utilization and timeliness results for all of them together, and how many projects failed the data element check.

## Find what to fix

Open **Details** under a project to see:

- Each data element, with the table and cell of the [Annual Performance Report (APR)](../hud/annual-performance-report.md) it's based on.
- The number of clients, days of service and beds behind the utilization rates.
- The fewest and most days taken to enter an enrollment.

If you have access to APRs, select **APR** beside the project's name to open the one that was run for it.

If you have permission to view clients, select **Client Details** for a list of the clients and their data. To save it as an Excel file, select **Download**. Your installation can be set to leave names, Social Security numbers and dates of birth out of the file.

To save the whole report, select **Download PDF**.

## Change the thresholds

The thresholds are in [Site Config](/admin/configs), under **Reporting Options**. You need permission to manage the site configuration. They apply to every project.

A report keeps the thresholds it was run with. After you change them, run the report again to use the new ones.

Turn on **Show Income Section** to include income at entry in the data element check.
