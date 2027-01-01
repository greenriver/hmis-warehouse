---
title: Add someone to a household
summary: Add an existing or new client to a household that is already enrolled in a project.
portals:
  - hmis
requires_features:
  - hmis
topics:
  - household-members
  - enrolling-clients
search_terms:
  - family
  - spouse
  - child
  - newborn
sources:
  - drivers/hmis/app/graphql/mutations/join_household.rb
  - drivers/hmis/app/models/hmis/hud/validators/enrollment_validator.rb
  - drivers/hmis/lib/form_data/default/records/enrollment.json
---

You need permission to edit enrollments and enroll clients in the project.

1. Open the enrollment of anyone in the household and select **Household**.
2. Select **+ Add Household Member**.
3. Search for the client. Enter at least three characters, then select **Search**.
4. Select **Add to Household** next to their name.
5. Enter the **Entry Date**, the day this person joined, and their **Relationship to HoH** (head of household).
6. Select **Enroll**.

If they aren't in HMIS, select **Add New Client** after you search. Fill in their details and the enrollment fields, then select **Create & Enroll Client**. You need permission to edit clients.

Then [complete the new member's intake assessment](../assessments/intake-assessment.md).

## If they are already enrolled in the project

HMIS shows **Conflicting Enrollment** if the client has another enrollment in the same project that overlaps the entry date. With permission to split and join households, you can move that enrollment into this household:

1. Select **Join Enrollments**.
2. Choose who should join. If you choose the head of the other household, everyone in it joins.
3. Choose each person's relationship to this household's HoH.
4. Review the change, then select **Join Enrollments**.

They keep the enrollment they had, including its entry date. If they were assigned to a unit, they no longer are. If this household has a unit, they are assigned to it.

## People they have been enrolled with before

If the HoH has been enrolled with other people in projects you can see, **+ Add Previously Associated Household Members** lists them, so you can add them without searching.
