---
title: Split a household
summary: Move one or more members into a household of their own in the same project, without exiting anyone.
portals:
  - hmis
requires_features:
  - hmis
topics:
  - household-members
search_terms:
  - remove from household
sources:
  - drivers/hmis/app/graphql/mutations/split_household.rb
  - drivers/hmis/app/models/hmis/auth_policies/hmis_enrollment_policy.rb
---

Split a household when members who enrolled together should now be tracked separately. You need permission to split households.

The current [head of household](../../glossary/head-of-household.md) (HoH) stays in the original household. To move that person instead, [change the head of household](change-the-head-of-household.md) first.

1. Open the enrollment of anyone in the household and select **Household**.
2. Open the menu on the row of someone who is moving, and select **Split → New Household**.
3. Choose everyone who is moving, then select **Add Relationships**.
4. Choose one HoH for the new household, and each other person's relationship to them. Someone moving alone becomes the HoH.
5. Select **Review Split**.
6. Check both households, then select **Split Enrollments**.

Members who move keep their enrollments, including entry dates. If they were assigned to a unit, they no longer are.

To put people back together, see [Add someone to a household](add-a-household-member.md).
