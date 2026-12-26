---
title: Community of Origin report
summary: Shows where clients were living before they enrolled, by state, Continuum of Care (CoC) and ZIP code.
portals:
  - warehouse
topics:
  - community-of-origin-report
sources:
  - drivers/boston_reports/app/controllers/boston_reports/warehouse_reports/community_of_origins_controller.rb
  - drivers/boston_reports/app/models/boston_reports/community_of_origin.rb
  - drivers/boston_reports/app/views/boston_reports/warehouse_reports/community_of_origins/_across_the_country.haml
  - drivers/boston_reports/app/views/boston_reports/warehouse_reports/community_of_origins/_header_counts.haml
  - drivers/boston_reports/app/views/boston_reports/warehouse_reports/community_of_origins/_top_zip_codes.haml
  - drivers/custom_imports_boston_community_of_origin/app/models/custom_imports_boston_community_of_origin/extensions/grda_warehouse/hud/enrollment_extension.rb
---

## Run the report

The report opens with the past month and the homeless [project types](../../glossary/project-type.md). To change them, select **Edit** in the **Select Universe** panel, then **Save & Update**. [Report filters](../using-reports/report-filters.md) explains the filters.

## Which enrollment is used

Each client is counted once, from one enrollment: the earliest one that matches your filters and was open during the period. The client's community of origin is the earliest location recorded for that enrollment.

A location usually comes from the client's last permanent ZIP code, or from community of origin data imported into the warehouse. If neither was recorded for that enrollment, the client has no community of origin in this report.

## Read the numbers at the top

- **Enrolled** is everyone counted in the report.
- **Entering** is the clients whose enrollment started during the period.
- **With Community of Origin** is how many of each group have a location that could be matched to a state.

If few clients have a community of origin, the maps and tables describe only that small group.

## Read the maps and tables

- **Across the Country** has a map of states and a table. The table lists [CoCs](../../glossary/continuum-of-care.md) in your own state first, then your state as a whole, then other states.
- **Top 10 Zip Codes** shows the ZIP codes that the most clients came from.

**Percent of Clients** is a share of the enrolled clients who have a community of origin, not of everyone enrolled. To see the number of clients behind a percentage in a table, hold your pointer over it.

The report shows totals only. It has no list of clients.

## Download the report

Select **Download Report**, then **PDF**.
