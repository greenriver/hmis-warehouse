---
title: Delete a client
summary: Permanently remove a client record that shouldn't exist, along with its enrollments and files.
portals:
  - hmis
requires_features:
  - hmis
topics:
  - client-details
search_terms:
  - mistake
  - restore
sources:
  - drivers/hmis/app/graphql/mutations/delete_client.rb
  - drivers/hmis/app/models/hmis/auth_policies/hmis_client_policy.rb
  - drivers/hmis/app/models/hmis/hud/client.rb
---

> [!WARNING]
> Deleting a client also deletes their [enrollments](../glossary/enrollment.md) in every project, with everything recorded in them, and their files, alerts and referrals. This can't be undone.

If the client has left a project, don't delete them. [Exit them from the project](../enrollments/assessments/exit-assessment.md) to keep their history.

If the client has two records, deleting one also deletes the enrollments on it. To keep the enrollments from both, someone with permission to merge clients in Open Path HMIS can merge the records.

You need permission to delete clients, and to edit them. If you don't see **Update Client Details** or **Delete Client**, you don't have both permissions for the client.

1. Open the client's profile and select **Update Client Details**.
2. Under **Form Navigation**, select **Delete Client**.

   ![Update Client Details page, with the Delete Client button outlined below the Form Navigation links](images/delete-a-client-1.png)

3. Read the message, then select **Confirm**. The client search page opens, unless you see a warning about a household. See "If the client is a head of household" below.

## If the client is a head of household

Deleting the client doesn't delete the other members or their enrollments.

If the client heads a household with two or more other members, Open Path HMIS warns you after you select **Confirm**, and doesn't delete the client yet. The warning lists each household that would have no [head of household (HoH)](../glossary/head-of-household.md), by its project and dates.

![Ignore Warnings message that lists one household, with the Cancel and Delete client anyway buttons](images/delete-a-client-2.png)

- To keep an HoH in each one, select a household in the warning to open its page for editing members, and [change its HoH](../enrollments/households/change-the-head-of-household.md). Do this for each household listed, then repeat the steps above to delete the client.
- **Delete client anyway** deletes the client and leaves those households without an HoH.

In a household of two, the other member becomes the HoH, and there is no warning.
