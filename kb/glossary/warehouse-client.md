---
title: Warehouse client
summary: The Open Path Warehouse's combined record for a person. It links the person's separate source records, which can come from one HMIS or several.
portals:
  - warehouse
search_terms:
  - unduplicated
sources:
  - app/controllers/clients_controller.rb
  - app/models/grda_warehouse/tasks/client_cleanup.rb
  - app/models/grda_warehouse/tasks/identify_duplicates.rb
  - app/models/grda_warehouse/warehouse_client.rb
---

A **source record**, or source client, is a client record as it came from a [data source](data-source.md). The [Open Path Warehouse](open-path-warehouse.md) doesn't merge source records into one. It keeps each of them, and links those for the same person to one warehouse client.

The warehouse client:

- takes details such as name and date of birth from its source records. Each is chosen separately, so the name can come from one record and the date of birth from another
- brings together the enrollments from all of them
- has its own **Warehouse ID**, which is different from the [Personal ID](client-ids.md) in an HMIS

Reports that count each client once usually count warehouse clients, so someone with three linked source records counts as one person.

The Open Path Warehouse can be set to link matching records automatically. Someone with permission to edit clients can also merge warehouse clients, or split one whose source records belong to different people.

If a person's source records are linked to different warehouse clients, the person is counted more than once until those warehouse clients are merged. See [Duplicate clients](../clients/duplicate-clients.md).
