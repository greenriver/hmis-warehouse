---
title: Day of service
summary: A date the Open Path Warehouse counts a client as served by a project. It doesn't always mean that staff recorded a service.
portals:
  - warehouse
search_terms:
  - extrapolated
  - service history
sources:
  - app/models/grda_warehouse/tasks/service_history/enrollment.rb
---

Many reports count only clients who had a service during the period. What counts depends on the project:

| Project | Days that count |
|---|---|
| Night-by-night shelter | Only dates with a recorded [bed night](bed-night.md) |
| Street outreach that records [current living situations](current-living-situation.md) | Only dates with a current living situation, which counts as a contact, or a bed night. A contact on the exit date counts |
| Any other project | Every day from entry until the exit date, without being recorded. The exit date doesn't count, unless the client entered that day. If the client hasn't exited, days count up to today. For imported data, they stop at the end of the period the import covers, or at the date its newest record was updated, if either is earlier |

So a client in an entry/exit shelter has a service every day they are enrolled. A client in a night-by-night shelter can be enrolled for a month and have none.

Other services that staff record, such as case management or a bus pass, don't add days of service.

An administrator can set the Open Path Warehouse to count a street outreach contact for the whole month it was in, up to today. Some reports still count only the date of the contact, such as the **Point in Time Count**.

A "homeless service" is a day of service in emergency shelter, safe haven, street outreach or transitional housing. Some reports leave out transitional housing, such as **HUD Chronic**, **Potentially Chronic Clients** and **Chronic Reconciliation**.
