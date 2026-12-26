---
title: Day of service
summary: A date the warehouse counts a client as served by a project. It doesn't always mean that staff recorded a service.
portals:
  - warehouse
sources:
  - app/models/grda_warehouse/tasks/service_history/enrollment.rb
---

Many reports count only clients who had a service during the period. What counts depends on the project:

| Project | Days that count |
|---|---|
| Night-by-night shelter | Only dates with a recorded [bed night](bed-night.md) |
| Street outreach that records [current living situations](current-living-situation.md) | Only dates with a current living situation, which counts as a contact, or a bed night |
| Any other project | Every day from entry until the exit date, without being recorded. The exit date doesn't count, unless the client entered that day |

So a client in an entry/exit shelter has a service every day they are enrolled. A client in a night-by-night shelter can be enrolled for a month and have none.

Other services that staff record, such as case management or a bus pass, don't add days of service.

Your installation, or a single project, can be set to count a contact for the whole month it was in.

A "homeless service" is a day of service that counts as time homeless, usually in emergency shelter, safe haven, street outreach or transitional housing.
