---
title: Update an enrollment
summary: Find where to change entry and exit dates, the move-in date and other enrollment details.
portals:
  - hmis
requires_features:
  - hmis
topics:
  - enrollment-details
search_terms:
  - correct
  - wrong date
sources:
  - drivers/hmis/app/graphql/types/hmis_schema/enrollment.rb
  - drivers/hmis/app/models/hmis/hud/validators/enrollment_validator.rb
  - drivers/hmis/lib/form_data/default/occurrence_point_forms/date_of_engagement.json
  - drivers/hmis/lib/form_data/default/occurrence_point_forms/move_in_date.json
---

Open the enrollment from the client's **Enrollments** page or the project's. The **Enrollment Overview** page opens. You need permission to edit enrollments to make changes. Changing the client's own details needs permission to edit clients.

| To change | Go to |
|---|---|
| Entry date | The intake assessment |
| Exit date or destination | The exit assessment |
| [Move-in date](../glossary/move-in-date.md) | **Enrollment Details**, on the overview page |
| Household members or relationships | **Household** |
| Name, date of birth or contact information | **Update Client Details**, under **Quick Actions** |

## Change the entry or exit date

1. In **Enrollment Details**, select the icon next to the date.
2. If the client is in a household, select their tab.
3. If the assessment is already submitted, select **Unlock Assessment**.
4. Change the date, then select **Submit**, or **Save & Submit** for a household.

If the intake isn't submitted yet, see [Complete an intake assessment](assessments/intake-assessment.md).

## Change the move-in date and similar details

Some details are recorded when they happen, not in an assessment. **Enrollment Details** shows the ones your project collects, such as **Move-in Date** or **Date of Engagement**. For what counts as engagement, see [Date of engagement](../glossary/date-of-engagement.md).

1. Select the pencil icon next to the detail.
2. Enter the date or other information.
3. Select **Save**.
