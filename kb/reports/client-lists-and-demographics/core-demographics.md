---
title: Core Demographics report
summary: Counts clients by age, gender, race, disability, household type, prior living situation and more, for the projects and dates you choose.
portals:
  - warehouse
topics:
  - core-demographics-report
sources:
  - drivers/core_demographics_report/app/models/core_demographics_report/core.rb
  - drivers/core_demographics_report/app/models/core_demographics_report/details.rb
  - drivers/core_demographics_report/app/models/core_demographics_report/disability_calculations.rb
  - drivers/core_demographics_report/app/models/core_demographics_report/dv_calculations.rb
  - drivers/core_demographics_report/app/models/core_demographics_report/household_type_calculations.rb
  - drivers/core_demographics_report/app/models/core_demographics_report/prior_calculations.rb
  - drivers/core_demographics_report/app/models/core_demographics_report/projects.rb
  - drivers/core_demographics_report/app/models/core_demographics_report/race_calculations.rb
  - drivers/core_demographics_report/app/models/core_demographics_report/relationship_calculations.rb
  - drivers/core_demographics_report/app/models/core_demographics_report/report_concern.rb
  - drivers/core_demographics_report/app/views/core_demographics_report/warehouse_reports/core/index.haml
---

For chronic homelessness, people newly entering homelessness and exits, use the [Demographic Summary](demographic-summary.md). It has many of the same tables.

## Run the report

The report opens with the previous calendar year and the homeless [project types](../../glossary/project-type.md). To change them, select **Edit** in the **Select Universe** panel, then **Save & Update**. [Report filters](../using-reports/report-filters.md) explains the filters.

To see two periods side by side, choose a **Comparison Period**.

## Who is counted

At the top of the page:

- **Unique Clients** counts each client once, however many [enrollments](../../glossary/enrollment.md) they have.
- **Households** is the number of clients who were a [head of household](../../glossary/head-of-household.md).

## Where the answers come from

| Section | Source |
|---|---|
| Ages | Age at the start of the period, or at entry if the client entered later |
| Race | The client's [warehouse record](../../glossary/warehouse-client.md). **Multi-Racial** means two or more races, not counting Hispanic/Latina/o |
| **Indefinite and Impairing Disabilities** | Disabilities recorded as [indefinite and impairing](../../glossary/disabling-condition.md). A client can be counted under several disabilities |
| **Relationship Breakdowns** | The client's most recent enrollment that matches your filters |
| **DV Victim/Survivor** | The latest answer dated within the period, from enrollments that match your filters. Percentages leave out clients with no answer in the period |
| Times and months homeless, and **Prior Living Situation** | Answers at entry to the client's most recent enrollment that matches your filters |
| **Clients in Projects** | All matching enrollments, so a client can be counted in several projects |

The **HIV/AIDS** row appears only if you have permission to see HIV status.

## Household types

A household's type depends on the ages of the people enrolled together during the period. That includes anyone left out by a filter about clients, such as age or veteran status. For example, if you limit the report to veterans, a veteran enrolled with a child is still in an adult and child household.

- **Adult only Households**: everyone is 18 or older.
- **Adult and Child Households**: at least one adult and one child.
- **Child only Households**: everyone is under 18.
- **Youth only Households**: everyone is 18 to 24. These are also counted as adult only.
- **Unknown**: someone's age is missing, and the others aren't a mix of adults and children.

A client with several enrollments can be in more than one type.

## See the clients behind a number

If you have permission to view clients, many of the counts are links. Select one to open the list in a new tab. There you can search it or select **Download Excel**. Names appear only where you have permission to see them.

To save the whole report, select **Download Report**, then **PDF** or **Excel**. These have counts, not lists of clients.
