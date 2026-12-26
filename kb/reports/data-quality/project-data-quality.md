---
title: Project Data Quality report
summary: Shows how complete and timely a project's data is, how full its beds and units are, and its outcomes, compared with goals set for your installation.
portals:
  - warehouse
topics:
  - project-data-quality-report
sources:
  - app/controllers/data_quality_reports_controller.rb
  - app/controllers/data_quality_reports_project_group_controller.rb
  - app/controllers/warehouse_reports/project/data_qualities_controller.rb
  - app/models/concerns/reporting/project_data_quality_reports/version_five/display.rb
  - app/models/concerns/reporting/project_data_quality_reports/version_five/support.rb
  - app/models/concerns/warehouse_reports/pii_detail_rows.rb
  - app/models/grda_warehouse/auth_policies/project_pii_policy.rb
  - app/models/grda_warehouse/report_token.rb
  - app/models/grda_warehouse/warehouse_reports/project/data_quality/base.rb
  - app/models/grda_warehouse/warehouse_reports/project/data_quality/version_five.rb
  - app/models/reporting/data_quality_reports/enrollment.rb
  - app/models/reporting/data_quality_reports/project.rb
  - app/views/admin/configs/_reporting_options.haml
  - app/views/data_quality_reports/version_five.haml
  - app/views/data_quality_reports/version_five/project_group/_summary.haml
  - app/views/warehouse_reports/project/data_qualities/show.haml
---

Each report covers one project or one [project group](../../glossary/project-group.md). You can run many at once. For a shorter check of several projects on one page, use the [Project Pass/Fail report](project-pass-fail.md).

## Run the report

1. Under **Project Search**, choose filters and select **Find Projects**. Combine filters to narrow the list.
2. Select the projects to report on. Open an organization to see its projects. Project groups that include any of the listed projects are at the bottom.
3. Under **Actions**, check **Generate** and choose the dates. They start as the last full federal fiscal year, October 1 to September 30.
4. Select **Run Selected Reports**.

The reports run in the background, and you get an email with a link when each one is done. You can also open a report from the list. For earlier ones, select **View Previous Reports**, which starts with the past three months.

You can open reports you ran and reports emailed to you. To open others, you need permission to view all reports.

## Email the report to contacts

Check **Email** as well as **Generate** to send each new report to the project's contacts and its organization's contacts. With **Email** alone, they get the latest report that already exists. A project group report goes to the contacts of every project in the group, and of those projects' organizations.

Only contacts subscribed to the **Data Quality Report Available** alert get the email. To add contacts or change their alerts, select **Manage contacts**. You need permission to edit contacts. The link in the email works only for the person it was sent to, after they sign in. To open the lists of clients, they still need permission to view clients.

## Read the results

Start with the **Data Quality Summary**. It lists completeness, activity, utilization and timeliness results that fall short of a goal, and other things to check, such as services recorded after exit. It shows **No issues** where nothing was found. The sections below it have the details.

| Section | What it shows |
|---|---|
| **Overview** | [Enrollments](../../glossary/enrollment.md) open at any time in the period, so a client enrolled twice counts twice. Households are counted by their heads of household. At night-by-night shelters, and street outreach projects that record [bed nights](../../glossary/bed-night.md), **Active Clients** includes only those with a service in the period |
| **Bed Utilization** and **Unit Utilization** | The average number of clients or households [served each night](../../glossary/day-of-service.md), compared with the beds or units in the project's inventory records. Left out if none of the report's projects are a type that has inventory. Street outreach, for example, doesn't |
| **Completeness** | How much of the required client and enrollment information was recorded. "Don't know", refused, not collected, missing and partial answers all count as incomplete. An invalid Social Security number counts as missing. Some items are checked only for adults or heads of household |
| **Time to Enter** and **Time to Exit** | The average number of days between a client's entry or exit and the day it was recorded, for clients who entered or exited in the period |
| **Outcomes** | Time in the project, changes in income, and the share of exits that were [to permanent housing](../../glossary/permanent-destination.md) |

For more about the calculations, open **How this Data is Computed** at the bottom of the report.

## See the clients behind a number

If you have permission to view clients, many of the numbers and charts open a list of clients. To save a list, select **Download Excel**. Your installation can be set to leave names, Social Security numbers and dates of birth out of downloads.

## Change the goals

The goals are in [Site Config](/admin/configs), under **Reporting Options**. You need permission to manage the site configuration. They apply to every project:

- **Completeness Goal** is used for completeness, bed and unit utilization, and the share of enrolled clients who were active.
- **Timeliness Goal** is the most days it should take, on average, to record an entry or exit.
- **Move-in-Date Threshold** sets when the summary lists a household for spending too long in permanent housing before [moving in](../../glossary/move-in-date.md).
- **Income Increase Goal** and **PH Destination Increase Goal** are the goal lines on the income and permanent housing charts.
