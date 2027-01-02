---
title: Enroll a client in a project
summary: Start an enrollment for one person or a household, including people who are new to HMIS.
portals:
  - hmis
requires_features:
  - hmis
topics:
  - enrolling-clients
search_terms:
  - admit
  - program
sources:
  - drivers/hmis/app/models/hmis/hud/enrollment.rb
  - drivers/hmis/app/models/hmis/hud/validators/enrollment_validator.rb
  - drivers/hmis/app/models/hmis/project_auto_enter_config.rb
  - drivers/hmis/lib/form_data/default/records/enrollment.json
  - drivers/hmis/lib/form_data/default/records/new_client_enrollment.json
---

You need permission to edit enrollments and enroll clients in the project. For a household, enroll the [head of household](../glossary/head-of-household.md) (HoH) first.

1. Open the project, select **Enrollments** in its menu, then **Add Enrollment**.
2. Search for the client. Enter at least three characters, then select **Search**.
3. Select **Enroll Client** next to their name.
4. Check the **Entry Date** and **Relationship to HoH**. The first person you enroll must be the HoH, even if they are alone.
5. Select **Enroll**.
6. To enroll another household member, select **+ Add Household Member**, search for them, then select **Add to Household**. Repeat for each person.

## If the client isn't in HMIS

After you search, select **Add New Client**. Fill in the client's details and the enrollment fields, then select **Create & Enroll Client**. You need permission to edit clients.

## Finish the enrollment

The [enrollment](../glossary/enrollment.md) is **Incomplete** until its intake assessment is submitted. Select **Intake Assessment**, or **Household Intakes** if there are several members. See [Complete an intake assessment](assessments/intake-assessment.md).

Some projects are set to complete enrollments automatically. In those, the client is fully enrolled at once, with a blank intake that you can fill in.

## If the entry date isn't accepted

The entry date can't be in the future, more than 20 years ago, outside the project's operating dates, or before the client was born.

HMIS also won't start an enrollment if the client is already enrolled in the project on that date. Use the enrollment they have, or correct its dates.
