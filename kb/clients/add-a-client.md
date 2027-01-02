---
title: Add a new client
summary: Create a client record for someone who isn't in Open Path HMIS yet.
portals:
  - hmis
requires_features:
  - hmis
topics:
  - client-details
search_terms:
  - register
  - nickname
  - maiden name
  - anonymous
  - refused
sources:
  - drivers/hmis/app/models/hmis/auth_policies/hmis_client_policy.rb
  - drivers/hmis/app/models/hmis/hud/processors/client_processor.rb
  - drivers/hmis/app/models/hmis/hud/validators/client_validator.rb
  - drivers/hmis/lib/form_data/default/fragments/client_demographics.json
  - drivers/hmis/lib/form_data/default/fragments/client_identification.json
  - drivers/hmis/lib/form_data/default/fragments/client_names.json
  - drivers/hmis/lib/form_data/default/records/client.json
---

To add a client and enroll them at the same time, start from the project. "If the client isn't in HMIS" in [Enroll a client in a project](../enrollments/enroll-a-client.md) has the steps.

You need permission to edit clients, which also lets you add them.

1. Select **Clients** at the top of the page.
2. [Search for the client](search-for-a-client.md) on that page to make sure they don't already have a record. Don't use the search box at the top of the page, which doesn't let you add a client.
3. If the client isn't in the results, select **Add New Client**. The button appears only after you search, and only if you have permission to add clients.

   ![Clients page after a search, with the Add New Client button outlined](images/add-a-client-1.png)

4. Fill in the form. You must enter a first or last name. You can leave the other fields blank, unless an administrator has changed the form to require them. To record a detail that the client can't or won't give, see "If a detail is partial or missing" below.

   ![Top of the Add New Client form, with the Name and Identification sections filled in](images/add-a-client-2.png)

5. Select **Create Client**. The new client's profile opens.

The client isn't enrolled in a project until you enroll them. To add or correct details later, see [Update a client's details](update-client-details.md).

**Veteran Status** isn't shown if the date of birth makes the client younger than 18.

## Add another name

You can record an alias, a nickname or a former name as well as the client's main name. Searches find the client by any of them.

1. In the **Name** section, select **Add Another Name**.
2. Enter the name and its **Name Data Quality**.
3. Select **Client's Primary Name** next to the name that Open Path HMIS should show. Only one name can be primary.

   ![Name section with two names, the first marked as the client's primary name](images/add-a-client-3.png)

HUD says to record the name that the client identifies with, unless the project's funder requires their legal name.

## If a detail is partial or missing

The name, date of birth and Social Security number (SSN) each have a data quality field. These are HUD's rules for choosing a response when you don't have the full detail:

| Response | Name | Date of birth | SSN |
|---|---|---|---|
| **Partial**, followed by the kind of detail | The name isn't the client's full and accurate name, such as a street name, a code name or a name changed for security reasons | The client can't or won't give the exact date, but gives their birth year or can estimate their age within one year | You have any SSN other than a complete and valid one, such as the last four digits |
| **Client doesn't know** | The client doesn't know or can't provide their name | The client can't estimate their age within one year | The client doesn't know or can't access their SSN |
| **Client prefers not to answer** | The client chooses not to give their name | The client won't give their birth year, or an age to estimate it from | The client won't give any part of their SSN |
| **Data not collected** | You didn't try to collect it | You didn't try to collect it | You didn't try to collect it |

- **If you have no name to enter,** make one up, because the form needs a first or last name. Choose the response that says why the real name is missing, not **Partial, street name, or code name**.
- **If you know only the birth year,** or work it out from the client's age, HUD says to enter 01/01 for the month and day, unless your Continuum of Care (CoC) already uses another date. Choose **Partial DOB**.
- **If you choose any response other than full or partial for the date of birth,** leave the date blank.

## If the client isn't saved

A message at the top of the form says what to fix:

- **First or Last name is required:** enter at least one of them for the primary name.
- **DOB cannot be in the future** or **DOB cannot be more than 120 years ago:** correct the year.

## If the client already had a record

Someone with permission to merge clients can combine the two records into one.
