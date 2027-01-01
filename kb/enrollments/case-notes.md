---
title: Add and print case notes
summary: Record notes about your work with a client during an enrollment, and print them.
portals:
  - hmis
requires_features:
  - hmis
topics:
  - case-notes
search_terms:
  - progress notes
sources:
  - drivers/hmis/app/models/hmis/auth_policies/hmis_client_policy.rb
  - drivers/hmis/app/models/hmis/hud/custom_case_note.rb
  - drivers/hmis/lib/form_data/default/records/case_note.json
---

Case notes belong to an [enrollment](../glossary/enrollment.md). If **Case Notes** isn't in the enrollment's menu, the project doesn't use them.

## Add a case note

You need permission to edit enrollments.

1. Open the client's enrollment and select **Case Notes**.
2. Select **Add Case Note**.
3. Enter the **Information Date** and the **Note**. Your installation may ask for more.
4. Select **Save**.

## Change or delete a case note

1. In the enrollment's **Case Notes**, select the note.
2. To change it, select **Edit**, make your changes and select **Save**.
3. To delete it, select **Delete**, then **Yes, delete Case Note**. This can't be undone.

## Read or print all of a client's notes

Open the client's profile and select **Case Notes** to see notes from the enrollments you can view. If you have permission to print case notes, select **Print**.
