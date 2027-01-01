---
title: HUD Chronic status
summary: Whether a client currently counts as chronically homeless in Open Path HMIS, based on their open enrollments.
portals:
  - hmis
requires_features:
  - hmis
topics:
  - enrollment-details
sources:
  - app/models/grda_warehouse/ch_enrollment.rb
  - drivers/hmis/app/graphql/types/hmis_schema/client.rb
  - drivers/hmis/app/models/hmis/auth_policies/hmis_client_policy.rb
---

**HUD Chronic** is in **Enrollment Details** on the **Enrollment Overview** page. It shows only while the enrollment is open. You need permission to view a client's HUD Chronic status.

HUD sets the criteria for [chronic homelessness](../glossary/chronic-homelessness.md).

## What the status means

| Status | When it shows |
|---|---|
| **Yes** | The client meets the criteria on at least one open enrollment in emergency shelter, safe haven or street outreach |
| **No** | The client doesn't meet the criteria on any of those enrollments, has no such enrollment, or has moved into permanent housing |

The status is about the client, not only the enrollment you're viewing. It is the same on all of their open enrollments, and it can come from an enrollment that you don't have access to.

A client has moved into permanent housing when an open permanent housing enrollment has a [move-in date](../glossary/move-in-date.md) of today or earlier.

## What it is based on

The status uses these parts of each enrollment:

- the client's [disabling condition](../glossary/disabling-condition.md) and disabilities recorded at entry
- the client's answers to the [prior living situation](../glossary/prior-living-situation.md) questions, including when this period of homelessness started
- time in the project since entry

**No** can also mean that some of these answers are missing, or that the client didn't know or preferred not to answer.

Only the client's own information counts. A client doesn't become **Yes** because someone else in their household is chronically homeless.

The status is recalculated overnight, so a change you make today doesn't show right away.
