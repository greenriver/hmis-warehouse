---
title: See who changed a client or enrollment
summary: The audit history lists changes to a client's details, or to an enrollment and its records, with who made each change and when.
portals:
  - hmis
requires_features:
  - hmis
topics:
  - audit-history
search_terms:
  - audit log
sources:
  - drivers/hmis/app/graphql/types/base_audit_event.rb
  - drivers/hmis/app/graphql/types/hmis_schema/client.rb
  - drivers/hmis/app/graphql/types/hmis_schema/enrollment.rb
  - drivers/hmis/app/models/hmis/filter/paper_trail_version_filter.rb
---

Clients and enrollments each have their own audit history:

| Audit history | What it covers | Permission |
|---|---|---|
| Client | The client's own details, such as name, date of birth, addresses and contact information | Audit clients |
| Enrollment | The enrollment and its records, such as assessments and services | Audit enrollments |

1. Open the client's profile, or the enrollment.
2. In the menu, under **Admin**, select **Audit History**.
3. To see the old and new values, select a row's entry under **Fields Changed**.

The **Action** column shows whether the record was created, updated or deleted. Some values are hidden, and show only that they changed.

To narrow the list, select **Filter**, choose a record type or **User**, then select **Apply Filters**. The record type filter is **Client Record Type** for a client and **Enrollment Record Type** for an enrollment.
