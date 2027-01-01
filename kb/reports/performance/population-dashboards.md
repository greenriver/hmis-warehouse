---
title: Population Dashboards
summary: Shows month by month how many people in one group, such as veterans or families, were enrolled, active, entering, returning to or leaving homelessness.
portals:
  - warehouse
topics:
  - population-dashboards
sources:
  - app/controllers/dashboards/base_controller.rb
  - app/models/concerns/reporting/monthly_reports/monthly_report_charts.rb
  - app/models/reporting/monthly_reports/base.rb
  - app/views/dashboards/base/_report_picker.haml
  - app/views/dashboards/base/_overview.haml
  - app/views/dashboards/base/_censuses.haml
  - app/views/dashboards/base/_entry.haml
  - app/views/dashboards/base/_exit.haml
  - app/views/dashboards/base/index.xlsx.axlsx
  - drivers/adult_only_households_sub_pop/app/models/adult_only_households_sub_pop/reporting/monthly_reports/adult_only_households.rb
  - drivers/adults_with_children_sub_pop/app/models/adults_with_children_sub_pop/reporting/monthly_reports/adults_with_children.rb
  - drivers/child_only_households_sub_pop/app/models/child_only_households_sub_pop/reporting/monthly_reports/child_only_households.rb
  - drivers/clients_sub_pop/app/models/clients_sub_pop/reporting/monthly_reports/clients.rb
  - drivers/non_veterans_sub_pop/app/models/non_veterans_sub_pop/reporting/monthly_reports/non_veterans.rb
  - drivers/veterans_sub_pop/app/models/veterans_sub_pop/reporting/monthly_reports/veterans.rb
---

There is a dashboard for each group. They all have the same charts and count in the same way.

## Which clients are in each dashboard

| Dashboard | Clients |
|---|---|
| All Clients | Everyone |
| Veteran | Clients whose [veteran status](../../glossary/veteran-status.md) is yes |
| Non-Veteran | Everyone else, including clients whose veteran status is unknown |
| Adult only Households | Clients 18 or older, enrolled with no one under 18 |
| Adult and Child Households | Adults enrolled with a child, and children enrolled with an adult |
| Child only Households | Clients under 18, enrolled with no one 18 or older |

The household dashboards use ages at entry to each enrollment.

Only enrollments in emergency shelter, safe haven, street outreach and transitional housing are included.

## When the numbers are updated

The dashboards read a table of monthly totals that is rebuilt with the daily import. Changes made in HMIS today don't show yet. The table goes back to a start date set for your installation.

## Choose what to show

The dashboards open on recent complete months. Change the filters under **Options**, then select **Update View**.

- Dates cover whole months.
- Age ranges use the client's age at entry.

## What is counted

The overview counts each client once for the whole period:

- **Enrolled Clients** had an open enrollment.
- **Active Clients** received a [homeless service](../../glossary/day-of-service.md) in at least one month.
- **Enterers** entered a project and received a service in the same month.
- **Exiters** left a project. They may still be enrolled somewhere else.

Households are counted by [head of household](../../glossary/head-of-household.md).

The other sections show each month:

- **Census** counts active clients by project type. A client who used two types of project in a month is in both lines, but only once in the total.
- **Entry and Re-Entry** shows two groups of the people who entered. Newly homeless clients were in their first homeless or housing enrollment in the warehouse. Re-entering clients came back more than 60 days after they last left a homeless project.
- **Exits to Permanent Housing** counts clients who left a project for a [permanent destination](../../glossary/permanent-destination.md).

## See the clients behind a number

Many numbers link to another report, such as [First Time Homeless](../client-lists-and-demographics/first-time-homeless.md), which opens in a new tab. You need access to that report to open it. Those reports use current data, so their totals can differ from the dashboard.

## Download the data

- **Supporting Data** is an Excel file with a row for each enrollment in each month. You need permission to view clients.
- **Report as PDF** saves the charts.
