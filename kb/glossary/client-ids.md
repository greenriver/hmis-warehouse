---
title: Client IDs
summary: The HMIS ID, Personal ID and Warehouse ID are different identifiers for the same client.
portals:
  - warehouse
  - hmis
search_terms:
  - unique identifier
sources:
  - drivers/hmis/app/models/hmis/hud/client_external_identifier_collection.rb
---

| ID | What it identifies |
|---|---|
| **HMIS ID** | One client record in Open Path HMIS. It is a number |
| **Personal ID** | One client record in the HMIS it came from. HUD requires every HMIS to create one, and it is included in HUD HMIS CSV files. In Open Path HMIS, it is usually a long mix of letters and numbers |
| **Warehouse ID** | One person in the [Open Path Warehouse](open-path-warehouse.md). It is a number, shared by all the records that the Open Path Warehouse has matched to that person |

Someone with two client records in Open Path HMIS has two HMIS IDs and two Personal IDs. If the Open Path Warehouse has matched the records, they have the same Warehouse ID.

Two HMISs can use the same Personal ID for different people, so a Personal ID is reliable only if you know which HMIS it came from.
