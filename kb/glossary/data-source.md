---
title: Data source
summary: The Open Path Warehouse's representation of one system that supplies data, such as an HMIS. Each project, client, and enrollment belongs to a single data source.
portals:
  - warehouse
search_terms:
  - vendor
sources:
  - app/models/grda_warehouse/data_source.rb
---

Data can arrive as files uploaded or sent to the [Open Path Warehouse](open-path-warehouse.md), or be entered directly, as with Open Path HMIS. The Open Path Warehouse can have several data sources.

Projects, clients and enrollments keep the IDs they had in their data source. Two data sources can use the same [Personal ID](client-ids.md) for different people, so a search for a Personal ID can find more than one person. To narrow the results, select **Filter** on the **Clients** page and choose a **Data Source**. In the enrollments on a client's page, the label on each row shows which data source it came from.

A person served by projects in two data sources has a record in each. When the Open Path Warehouse matches the two records, it links them to one [warehouse client](warehouse-client.md).

If you have permission to view projects, you can see a list under **Data**, then **Data Sources**. It shows each data source that you have access to, or that has a project or organization you have access to.

To add data by hand, see [Upload a HUD HMIS CSV file](../imports-and-exports/imports/upload-hmis-csv.md).
