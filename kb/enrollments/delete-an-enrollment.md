---
title: Delete an enrollment
summary: Remove an enrollment that was created by mistake.
portals:
  - hmis
requires_features:
  - hmis
topics:
  - enrollment-details
search_terms:
  - cancel
sources:
  - drivers/hmis/app/graphql/mutations/delete_assessment.rb
  - drivers/hmis/app/graphql/mutations/delete_enrollment.rb
  - drivers/hmis/app/graphql/mutations/deletes_household_enrollments.rb
  - drivers/hmis/app/models/hmis/auth_policies/hmis_custom_assessment_policy.rb
  - drivers/hmis/app/models/hmis/auth_policies/hmis_enrollment_policy.rb
---

If the client was enrolled and has left, don't delete the enrollment. [Exit them from the project](assessments/exit-assessment.md) to keep their history.

> [!WARNING]
> Deleting an enrollment also deletes its services, assessments, case notes and files. This can't be undone.
>
> Deleting the head of household's enrollment deletes the enrollment of everyone in the household. To keep the others, [change the head of household](households/change-the-head-of-household.md) first.

## If the intake isn't submitted

You need permission to edit enrollments.

1. Open the client's enrollment.
2. On the **Enrollment Overview** page, select **Delete Enrollment**.
3. Select **Yes, delete Enrollment**.

## If the intake is submitted

The enrollment is deleted along with its intake. You need permission to delete enrollments.

1. Open the client's enrollment and select **Assessments**.
2. Open the intake assessment. If the client is in a household, make sure their tab is selected.
3. Select **Delete**, then **Yes, delete enrollment** or **Yes, delete enrollments**.
