---
title: Veteran status
summary: Whether a client has ever served in the U.S. Armed Forces, as defined by HUD.
portals:
  - warehouse
  - hmis
search_terms:
  - military
  - vet
sources:
  - app/models/concerns/veteran_status_calculator.rb
---

The answer is yes for anyone who served, for any length of time and whatever their discharge status. That includes someone with a dishonorable discharge, even though it can limit which veterans' benefits they can get.

The answer is no for someone who:

- attended training but was discharged before reporting to a duty station
- was in the Reserves or National Guard but was never activated or deployed

HUD asks for it for every adult. It belongs to the client, not to an [enrollment](enrollment.md), so there is one answer however many projects they enter. It can also be "Client doesn't know", "Client prefers not to answer" or "Data not collected".

In the warehouse, a client whose records come from several places can have different answers. If any of them is yes, the warehouse counts the client as a veteran, unless someone has marked them as a verified non-veteran.
