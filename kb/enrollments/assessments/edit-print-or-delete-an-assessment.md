---
title: Edit, print or delete an assessment
summary: Correct a submitted assessment, print a copy, or delete one that was added by mistake.
portals:
  - hmis
requires_features:
  - hmis
topics:
  - hud-assessments
sources:
  - drivers/hmis/app/graphql/mutations/delete_assessment.rb
  - drivers/hmis/app/graphql/mutations/submit_assessment.rb
  - drivers/hmis/app/models/hmis/auth_policies/hmis_custom_assessment_policy.rb
---

Open the client's enrollment, select **Assessments**, then select the assessment. A submitted assessment opens as read-only.

## Edit

You need permission to edit enrollments.

1. Select **Unlock Assessment**.
2. Make your changes.
3. Select **Submit**, or **Save & Submit** for a household.

If the assessment is still in progress, you can change it without unlocking it.

Edit an assessment to correct a mistake. If the client's situation has changed since then, [add an update](update-annual-and-post-exit-assessments.md) instead.

## Print

Select **Print** on a submitted assessment. A copy for printing opens in a new tab.

## Delete

> [!WARNING]
> Deleting an intake deletes the enrollment. If the client is the head of household, it deletes the enrollment of everyone in the household. This can't be undone. See [Delete an enrollment](../delete-an-enrollment.md).

1. Select **Delete**.
2. Read the message, then select **Yes, delete assessment**. For an intake, the button says **Yes, delete enrollment** or **Yes, delete enrollments**.

Deleting an exit assessment reopens the enrollment.

The permission you need depends on the assessment:

| Assessment | Permission |
|---|---|
| In progress | Edit enrollments |
| Submitted intake | Delete enrollments |
| Any other submitted assessment | Delete assessments |
