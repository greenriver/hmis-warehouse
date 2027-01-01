---
title: Search for a client in HMIS
summary: Find a client by name, date of birth, Social Security number (SSN) or ID. Search before you add someone, so they don't end up with two records.
portals:
  - hmis
requires_features:
  - hmis
topics:
  - finding-clients
search_terms:
  - look up
sources:
  - drivers/hmis/app/models/hmis/auth_policies/hmis_client_policy.rb
  - drivers/hmis/app/models/hmis/hud/client.rb
---

Select **Clients** at the top of the page. You need permission to view clients. Next to **Search Type**, choose **Broad Search** or **Specific Search**.

## Broad search

Type at least three characters in the search box, then press Enter. You can search by:

| Search by | How to enter it |
|---|---|
| Name | The first few letters of the first and last name, such as `ja sm` for Jane Smith |
| Date of birth | `mm/dd/yyyy` |
| SSN | The full number with dashes, `xxx-yy-zzzz` |
| ID | The client's [HMIS ID, Personal ID or Warehouse ID](../glossary/client-ids.md) |

## Specific search

Fill in one or more fields, then select **Search**. Results match everything you enter.

- **First Name** and **Last Name** match the start of a name, common nicknames and names that sound alike.
- **SSN** can be the last four digits.
- **Date of Birth** must match exactly.
- **Personal ID** finds one record. Enter it without other fields.

## Results

Select a client to open their profile.

If you can't find someone, try fewer letters, another spelling or their date of birth. Your access also affects who is listed. You see clients enrolled in projects where you can view clients, and clients with no enrollments. Clients marked as restricted are listed only if you have permission to view them.

If the person isn't in HMIS, [add a new client](add-a-client.md).
