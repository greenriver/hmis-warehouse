---
title: About assessments
summary: Which assessment to use at intake, during an enrollment, at exit and afterwards.
portals:
  - hmis
requires_features:
  - hmis
topics:
  - hud-assessments
sources:
  - drivers/hmis/app/models/hmis/enrollment_assessment_eligibility_list.rb
  - drivers/hmis/app/models/hmis/form/definition.rb
  - drivers/hmis/app/models/hmis/reminders/reminder_generator.rb
---

| Assessment | When | How many |
|---|---|---|
| [Intake](intake-assessment.md) | When the client enters the project | One |
| [Update](update-annual-and-post-exit-assessments.md) | When something changes during the enrollment | As many as needed |
| [Annual](update-annual-and-post-exit-assessments.md) | Around each anniversary of the enrollment | One a year |
| [Exit](exit-assessment.md) | When the client leaves the project | One |
| [Post-exit](update-annual-and-post-exit-assessments.md) | After exit, if your project collects one | One |

The questions depend on the project, its funding and the client. For example, some are only for adults and the head of household. Your installation may also have assessments of its own.

## Start an assessment

You need permission to edit enrollments.

1. Open the client's enrollment and select **Assessments**.
2. Select **New Assessment**, then choose one. Assessments that HUD defines start with **HUD**.

While the client's intake isn't submitted, you see **Finish Intake** instead.

## Save or submit

**Save and finish later** keeps your answers but leaves the assessment in progress. The enrollment doesn't change until you select **Submit**. A few assessments can only be submitted.

If answers are missing or look wrong, HMIS shows errors to fix, or warnings that you can confirm.

## Copy an earlier assessment

When you start an intake, update, annual, exit or post-exit assessment, you can fill it in from an earlier one. Select **Autofill Assessment**, then **Select** next to the one to copy. This replaces anything you have entered. The date isn't copied. Check every answer, because some may have changed.
