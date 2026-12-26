---
title: Warehouse client
summary: The warehouse's combined record for a person. It links the person's separate source records, which can come from more than one HMIS.
portals:
  - warehouse
sources:
  - app/models/grda_warehouse/tasks/client_cleanup.rb
  - app/models/grda_warehouse/warehouse_client.rb
---

A **source record**, or source client, is a client record as it came from a [data source](data-source.md). The warehouse keeps source records separate, and links each one to a warehouse client.

The warehouse client:

- takes details such as name and date of birth from its source records
- brings together the enrollments from all of them
- has its own **Warehouse ID**, which is different from the [Personal ID](client-ids.md) in an HMIS

Reports that count each client once usually count warehouse clients, so someone with three linked source records counts as one person.

If a person's source records are linked to different warehouse clients, they are counted more than once until those are merged. See [Duplicate clients](../clients/duplicate-clients.md).
