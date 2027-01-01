---
title: Complete an intake assessment
summary: The intake assessment records a client's situation when they enter a project. Submitting it completes the enrollment.
portals:
  - hmis
requires_features:
  - hmis
topics:
  - hud-assessments
  - enrolling-clients
search_terms:
  - admission
  - program
sources:
  - drivers/hmis/app/graphql/mutations/submit_assessment.rb
  - drivers/hmis/app/graphql/mutations/submit_household_assessments.rb
  - drivers/hmis/app/models/hmis/project_auto_enter_config.rb
  - drivers/hmis/lib/form_data/default/assessments/base_intake.json
---

Until the intake is submitted, the enrollment is **Incomplete**. You can't add other assessments, or exit the client. You need permission to edit enrollments.

Answer for the client's situation on the entry date, even if you fill in the form later.

## A client enrolled alone

1. Open the client's enrollment and select **Household**, then **Intake Assessment**.
2. Check the **Entry Date** and answer the questions.
3. Select **Submit**, or **Save and finish later**.

## A household

1. Open the enrollment of anyone in the household and select **Household**, then **Household Intakes**.
2. Fill in the first person's assessment, then select **Save Assessment**.
3. Select **Next Client** and do the same for each person.
4. After the last person, open the **Complete Intake** tab.
5. Choose the members whose intakes are ready, then select **Submit**.

Submit the head of household's intake before the other members', or at the same time.

## Projects that complete enrollments automatically

Some projects are set to complete each enrollment as soon as you enroll the client, with a blank intake. To fill it in, open the intake and select **Unlock Assessment**.
