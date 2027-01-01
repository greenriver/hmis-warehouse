---
title: Chronic homelessness calculations
summary: The Open Path Warehouse works out chronic homelessness in more than one way, so the same client can count as chronically homeless in one place and not in another.
portals:
  - warehouse
topics:
  - hud-chronic-report
  - potentially-chronic-report
sources:
  - app/models/concerns/hud_chronic_definition.rb
  - app/models/grda_warehouse/ch_enrollment.rb
  - app/models/grda_warehouse/tasks/chronically_homeless.rb
  - app/views/clients/chronic/_chronic_calculator.haml
  - app/views/clients/enrollments/show.haml
---

HUD sets the criteria for [chronic homelessness](../glossary/chronic-homelessness.md). All four calculations require a [disabling condition](../glossary/disabling-condition.md). They differ in how they work out time homeless.

| Calculation | What it looks at | Where it is used |
|---|---|---|
| At entry | One enrollment: the client's [prior living situation](../glossary/prior-living-situation.md) answers | The CoC APR and ESG CAPER, and **Chronic at Entry** on a client's enrollment page |
| At a point in time | The same as at entry. For emergency shelter, safe haven and street outreach, it adds time in the project up to a date | The Point-in-Time count, and **Chronic at Most Recent Date Served** on a client's enrollment page |
| HUD Chronic | All of the client's emergency shelter, safe haven and street outreach enrollments open on a date, using the homeless history the client reported | The **HUD Chronic** report, and the client's **Chronic** tab |
| Potentially chronic | The homeless time recorded in the client's enrollments over the past three years, not the history they reported | The **Potentially Chronic Clients** report, and the client's **Chronic** tab |

Despite its name, the HUD Chronic calculation isn't the one used in reports to HUD.

## Why results differ

- **One enrollment or several.** A client can meet the criteria on one enrollment and not on another. The HUD Chronic calculation can combine answers from different open enrollments.
- **Reported or recorded history.** Homelessness that the client reported but no project recorded doesn't count in the potentially chronic calculation. Time recorded in enrollments that have ended counts only in that calculation.
- **The date.** A client who didn't meet the criteria at entry can meet them later, as time in shelter or outreach adds up.
- **The household.** HUD reports can count a client as chronically homeless because of another member of their household. The HUD Chronic and potentially chronic calculations look only at the client.

## See the results for one client

- The client's **Chronic** tab shows **Experiencing Chronic Homelessness (HUD)** and **Potentially Experiencing Chronic Homelessness (data-based)** for a date you choose. You need permission to view the chronic tab.
- The client's enrollment page shows the at-entry and point-in-time results for that enrollment. To open it, select the entry date in the client's list of enrollments. You need permission to view enrollment details.
