---
title: Change the head of household
summary: Make another member the head of household (HoH), for example before the current HoH exits.
portals:
  - hmis
requires_features:
  - hmis
topics:
  - household-members
sources:
  - drivers/hmis/app/graphql/mutations/update_relationship_to_ho_h.rb
  - drivers/hmis/app/models/hmis/hoh_change_handler.rb
---

You need permission to edit enrollments.

1. Open the enrollment of anyone in the household and select **Household**.
2. Open the menu on the new HoH's row and select **Make Head of Household**.
3. Read any warnings, then select **Confirm**.
4. Check everyone's relationships, and [correct any that are wrong](change-a-relationship.md).

HMIS sets the previous HoH's relationship to the new one.

## Move-in date

If the household has [moved in](../../glossary/move-in-date.md), check that the new HoH's enrollment has the right **Move-in Date**.

## Who to choose

HMIS warns you if the new [HoH](../../glossary/head-of-household.md) is under 18 and the household has an adult, has already exited while others are still enrolled, or has an incomplete enrollment when others don't.
