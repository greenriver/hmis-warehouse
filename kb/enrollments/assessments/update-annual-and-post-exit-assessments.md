---
title: Complete update, annual and post-exit assessments
summary: Record changes during an enrollment, the yearly assessment, and follow-up after a client exits.
portals:
  - hmis
requires_features:
  - hmis
topics:
  - hud-assessments
search_terms:
  - reassessment
sources:
  - drivers/hmis/app/models/hmis/enrollment_assessment_eligibility_list.rb
  - drivers/hmis/app/models/hmis/reminders/reminder_generator.rb
  - drivers/hmis/lib/form_data/default/assessments/base_annual.json
  - drivers/hmis/lib/form_data/default/assessments/base_post_exit.json
  - drivers/hmis/lib/form_data/default/assessments/base_update.json
---

You need permission to edit enrollments.

1. Open the client's enrollment and select **Assessments**.
2. Select **New Assessment**, then **HUD Update Assessment**, **HUD Annual Assessment** or **HUD Post Exit Assessment**.
3. Enter the date the information was collected and answer the questions.
4. Select **Submit**, or **Save and finish later**.

Each person has their own assessment. Repeat the steps in each household member's enrollment.

## Update

Use an update when something changes while the client is enrolled, such as income, benefits or a disability. To fix a mistake in an earlier assessment, [edit that assessment](edit-print-or-delete-an-assessment.md) instead.

**Household Tasks** on the **Enrollment Overview** page shows **Perform Update Assessment** when a member turns 18, because some questions are only for adults.

## Annual

Projects that HUD requires to do annual assessments need one for every year a client stays enrolled, even if nothing has changed. An update doesn't count as one.

The date must be within 30 days before or after the anniversary of the head of household's entry date. Assess everyone in the household at the same time. Members who joined after the anniversary don't need one until the next year.

**Household Tasks** shows **Perform Annual Assessment** from 30 days before the anniversary.

## Post-exit

The post-exit assessment is available after the exit assessment is submitted, if your project collects it. HUD allows this information to be collected for up to 180 days after exit.
