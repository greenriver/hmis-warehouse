---
title: Data source
summary: The warehouse's representation of one system that supplies data, such as an HMIS. Each project, client, and enrollment belongs to a single data source.
portals:
  - warehouse
sources:
  - app/models/grda_warehouse/data_source.rb
---

Data can arrive as files uploaded or sent to the warehouse, or be entered directly, as with Open Path HMIS. An installation can have several data sources.

Records keep the IDs they had in their data source. Two data sources can use the same [Personal ID](client-ids.md) for different people, so check the data source as well as the ID when you look someone up.

A person served by projects in two data sources has a record in each. When the warehouse matches the two records, it links them to one [warehouse client](warehouse-client.md).

If you have access, you can see the list under **Data**, then **Data Sources**. To add data by hand, see [Uploading a HUD HMIS CSV file](../imports-and-exports/imports/upload-hmis-csv.md).
