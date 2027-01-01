---
title: Report filters
summary: How the common report filters work, and how they combine to set a report's universe, meaning the clients and projects it covers.
portals:
  - warehouse
topics:
  - report-filters
sources:
  - app/models/concerns/filter/control_sections.rb
  - app/models/filters/criteria/filter_for_age.rb
  - app/models/filters/criteria/filter_for_projects.rb
  - app/models/filters/filter_base.rb
  - app/models/filters/hud_filter_base.rb
  - app/views/filters/_filters.haml
  - app/views/filters/filter_controls/_sidebar.haml
  - app/views/hud_reports/_project_filter.haml
  - app/views/hud_reports/_report_form_fields.haml
---

Each report has its own set of filters, but they usually follow one of two patterns: filters that narrow the results, or a list of projects that you build up.

## Filters that narrow the results

Many reports have a form at the top of the page. Others have a **Select Universe** panel beside the results. To change that panel, select **Edit**, or select the name of a filter, then select **Save & Update**.

- Several choices in one filter widen it. Choosing two organizations includes projects in either one.
- Most filters you add narrow the results. For example, choosing an organization and an age range includes only clients who match both.
- An empty filter usually doesn't limit anything.
- **Including CE homeless at entry?** and **Including CE Current Living Situation Homeless** widen the results. They add clients from [Coordinated Entry (CE)](../../glossary/coordinated-entry.md) enrollments who aren't in the project types you chose.
- **Projects** and **Project Groups** work as one filter. If you use both, the report includes the projects you chose and the projects in the [groups](../../glossary/project-group.md).

To clear your choices in the **Select Universe** panel, select **Edit**, then **Reset to Default**.

## Projects to Include

HUD reports, and some others, have a section called **Projects to Include**. These choices add up instead of narrowing. If you choose one project and a project type, the report covers that project and every project of that type.

The projects are then limited to the **CoC Codes** you chose, and to any funders. A list beside these choices shows the projects included, so check it before you run the report.

## Common filters

| Filter | What it does |
|---|---|
| **Start Date** and **End Date** | The period the report covers |
| **Reporting Period** | The same, on reports with a **Select Universe** panel. It has a maximum length, set for your installation. If you choose a longer period, the end date is moved earlier |
| **Comparison Period** | Compares the results with the same period in the prior year, the prior period or the prior federal fiscal year (October 1 to September 30) |
| **Project Types** or **Population by Project Type** | [Types of project](../../glossary/project-type.md), such as emergency shelter (ES) or street outreach (SO). **Only Homeless** means emergency shelter, transitional housing, safe haven and street outreach |
| **CoC Codes** or **CoC Limit** | [Continuums of Care](../../glossary/continuum-of-care.md). Outside HUD reports, this usually appears only if your installation covers several CoCs |
| **Sub-Population** | One group, such as [veterans](../../glossary/veteran-status.md) or adult-only households |
| **Age Ranges** | Age at the start of the period, or at entry if the client entered later |
| **Only Heads of Household?** or **Limit to heads of household** | Leaves out household members other than the [head of household](../../glossary/head-of-household.md) |
| **Require Service?** | Includes only clients with a [service or contact](../../glossary/day-of-service.md) during the period. When it's off, being enrolled during the period is enough |

## If a filter or project is missing

- On many reports, the project, organization, data source and funding filters appear only if you have permission to view project-related filters. Some reports don't offer them all.
- Project lists show only the projects you have access to report on.

A report that ran with fewer projects than you expected may be limited by your access. See [Finding and running reports](finding-and-running-reports.md).
