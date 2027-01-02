---
title: Record services or bed nights for several clients
summary: Record the same service, or a night in a shelter, for many clients at once.
portals:
  - hmis
requires_features:
  - hmis
topics:
  - recording-services
search_terms:
  - multiple clients
  - attendance
sources:
  - drivers/hmis/app/graphql/mutations/bulk_assign_service.rb
  - drivers/hmis/app/graphql/mutations/bulk_remove_service.rb
---

Open the project, then select **Bulk Services** or **Bed Nights** in its menu. Each appears only if the project uses it. You need permission to edit enrollments.

1. Choose the **Service Type** and **Service Date**. For [bed nights](../../glossary/bed-night.md), choose only the date. If the project covers more than one [CoC](../../glossary/continuum-of-care.md), also choose the **CoC Code**.
2. Find clients. Use **Search Clients**, or list clients by when they last had the service.
3. Select **Assign** next to each client. To record it for several at once, select their checkboxes, then the **Assign** button above the list.

## Clients who aren't enrolled

A search finds clients from outside the project too. If someone isn't enrolled on the date you chose, the button is **Enroll + Assign**. It enrolls them in the project from that date, in a household of their own, and records the service. You need permission to enroll clients. Their [intake assessment](../assessments/intake-assessment.md) still has to be completed, unless your project completes enrollments automatically.

To enroll a family together, or someone new to HMIS, search first, then select **Add New Client** above the results. Choose **Add New Household** or **Add New Client**. This enrolls them but doesn't record the service, so select **Assign** for each person afterwards. You need permission to edit clients.

## Remove a service

When a client has the service on that date, their button is **Assigned**. Select it to remove the service. For several clients, select the checkboxes of people who have the service on that date, then **Remove**.
