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
sources:
  - drivers/hmis/app/models/hmis/auth_policies/hmis_client_policy.rb
  - drivers/hmis/app/models/hmis/hud/validators/client_validator.rb
  - drivers/hmis/lib/form_data/default/records/client.json
---

You need permission to edit clients.

1. Open the client's profile.
2. Select **Update Client Details**.
3. Make your changes. You can change the date of birth or SSN only if you have permission to see it.
4. Select **Save Changes**.

The button is also under **Quick Actions** on an enrollment's overview page.

Changes apply to the client's record everywhere, not only in one [enrollment](../glossary/enrollment.md). To change entry, exit or move-in dates, see [Update an enrollment](../enrollments/update-an-enrollment.md). To change the photo, see [Add or change a client's photo](client-photo.md).

## Change the primary name

To replace the main name but keep the old one, select **Add Another Name**, enter the new name and choose **Client's Primary Name** for it.
