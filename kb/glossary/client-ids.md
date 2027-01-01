---
title: Client IDs
summary: The HMIS ID, Personal ID and Warehouse ID are different identifiers for the same client.
portals:
  - warehouse
  - hmis
search_terms:
  - unique identifier
sources:
  - app/models/concerns/client_search.rb
  - drivers/hmis/app/models/hmis/hud/client_external_identifier_collection.rb
---

| ID | What it identifies |
|---|---|
| **HMIS ID** | One client record in Open Path HMIS. It is a number |
| **Personal ID** | One client record in the HMIS it came from. HUD requires every HMIS to create one, and it is included in HUD HMIS CSV files. In Open Path HMIS, it is usually a long mix of letters and numbers |
| **Warehouse ID** | One person in the warehouse. It is a number, shared by all the records that the warehouse has matched to that person |

Someone with two client records has two HMIS IDs and two Personal IDs. If the warehouse has matched the records, they have the same Warehouse ID.

Two HMISs can use the same Personal ID for different people, so a Personal ID is reliable only if you know which HMIS it came from.

In HMIS, you can [search by any of these IDs](../clients/search-for-a-client.md). A Warehouse ID can find more than one record. If two records were merged in HMIS, the HMIS ID of either one finds the merged record.
