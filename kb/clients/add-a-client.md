---
title: Add a new client
summary: Create a client record for someone who isn't in HMIS yet.
portals:
  - hmis
requires_features:
  - hmis
topics:
  - client-details
search_terms:
  - register
sources:
  - drivers/hmis/app/models/hmis/hud/processors/client_processor.rb
  - drivers/hmis/app/models/hmis/hud/validators/client_validator.rb
  - drivers/hmis/lib/form_data/default/records/client.json
---

To enroll the person at the same time, start from the project instead. See [Enroll a client in a project](../enrollments/enroll-a-client.md).

You need permission to edit clients.

1. [Search for the client](search-for-a-client.md) to make sure they don't already have a record. **Add New Client** appears after you search.
2. Select **Add New Client**.
3. Fill in the form. A first or last name is required. Your installation may require or ask for other details.
4. Select **Create Client**. The new client's profile opens.

## Other names

To record an alias or a former name, select **Add Another Name**. Choose **Client's Primary Name** for the name that HMIS should show. A client has one primary name, and searches find the others too.

## Details the client doesn't know or won't give

Record what you have, then use the data quality fields, such as **Name Data Quality**, to say whether it is full, partial or not given.
