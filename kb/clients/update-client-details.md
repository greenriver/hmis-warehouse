---
title: Update a client's details
summary: Change a client's name, date of birth, SSN, demographics or contact information.
portals:
  - hmis
requires_features:
  - hmis
topics:
  - client-details
search_terms:
  - address
  - phone number
  - email
  - race
  - gender
  - edit
  - correct
  - misspelled
  - legal name
sources:
  - drivers/hmis/app/models/hmis/auth_policies/hmis_client_policy.rb
  - drivers/hmis/app/models/hmis/hud/validators/client_validator.rb
  - drivers/hmis/lib/form_data/default/fragments/client_contact_information.json
  - drivers/hmis/lib/form_data/default/fragments/client_demographics.json
  - drivers/hmis/lib/form_data/default/fragments/client_identification.json
  - drivers/hmis/lib/form_data/default/fragments/client_names.json
  - drivers/hmis/lib/form_data/default/records/client.json
---

You need permission to edit clients. If you don't see **Update Client Details**, you don't have that permission for the client.

1. [Search for the client](search-for-a-client.md) and open their profile.
2. Select **Update Client Details**.

   ![Client's profile with the Update Client Details button outlined](images/update-client-details-1.png)

3. Make your changes. You can change several details before you save. For a new name, address, phone number or email, see the sections below.
4. To correct the date of birth or Social Security number (SSN), go to the **Identification** section. You can change either one only if you have permission to see it, and the form leaves out the ones you can't change. Permission to see only the last four digits of the SSN isn't enough.
5. Select **Save Changes** at the bottom of the form. The client's profile opens again with the new details.

**Update Client Details** is also under **Quick Actions** on an enrollment's **Enrollment Overview** page. There, the form opens in a window, which closes when you save.

Changes apply to the client's record everywhere, not only in one [enrollment](../glossary/enrollment.md). To change entry, exit or move-in dates, see [Update an enrollment](../enrollments/update-an-enrollment.md). To change the photo, see [Add or change a client's photo](client-photo.md).

The name, date of birth and SSN each have a data quality field. To choose a response when a detail is partial or missing, see [Add a new client](add-a-client.md).

## Change the primary name

The primary name is the one that Open Path HMIS shows for the client. To correct a misspelling, edit the name itself. To replace the primary name but keep the old one:

1. In the **Name** section of the form, select **Add Another Name**.
2. Enter the new name and its **Name Data Quality**.
3. Select **Client's Primary Name** below the new name.

   ![Name section with two names, the second marked as the client's primary name](images/update-client-details-2.png)

4. Select **Save Changes**. Searches still find the client by the old name.

To remove a name, select **Delete Name** below it, then **Save Changes**. You can't delete the primary name until you make another name primary.

## Add or remove contact information

A client can have more than one address, phone number and email.

1. In the **Contact Information** section of the form, select **Add Address**, **Add Phone Number** or **Add Email**. If the client already has one, the button says **Add Another Address**, **Add Another Phone Number** or **Add Another Email**.
2. Fill in the details.
3. Select **Save Changes**. The new entry is listed under **Contact Information** on the client's profile.

To correct an entry, type over it. To remove one, select **Delete Address**, **Delete Phone Number** or **Delete Email** below it. Then select **Save Changes**.

## If your changes aren't saved

A message at the top of the form says why:

- **First or Last name is required:** enter at least one of them for the primary name.
- **DOB cannot be in the future** or **DOB cannot be more than 120 years ago:** correct the year.
- **Your changes couldn't be saved because someone else made updates to the same data:** refresh the page, then make your changes again. Refreshing clears what you entered.
