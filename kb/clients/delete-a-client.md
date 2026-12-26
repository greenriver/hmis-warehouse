---
title: Delete a client
summary: Permanently remove a client record that shouldn't exist, along with its enrollments and files.
portals:
  - hmis
requires_features:
  - hmis
topics:
  - client-details
sources:
  - drivers/hmis/app/graphql/mutations/delete_client.rb
  - drivers/hmis/app/models/hmis/hud/client.rb
---

> [!WARNING]
> Deleting a client also deletes their [enrollments](../glossary/enrollment.md), files and alerts. This can't be undone.

If the client has left a project, don't delete them. [Exit them from the project](../enrollments/assessments/exit-assessment.md) to keep their history.

You need permission to delete clients, and to edit them.

1. Open the client's profile and select **Update Client Details**.
2. Select **Delete Client**.
3. Read the message, then select **Confirm**.

## If the client is a head of household

If the client heads a household with two or more other members, HMIS warns you and lists the households that would have no [head of household (HoH)](../glossary/head-of-household.md).

- To keep an HoH in each one, select a household and [change its HoH](../enrollments/households/change-the-head-of-household.md) before you delete the client.
- **Delete client anyway** deletes the client and leaves those households without an HoH.

In a household of two, the other member becomes the HoH.
