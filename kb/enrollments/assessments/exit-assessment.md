---
title: Exit a client or household
summary: Submit an exit assessment when a client leaves a project. It records the exit date and destination, and closes the enrollment.
portals:
  - hmis
requires_features:
  - hmis
topics:
  - exits
  - hud-assessments
search_terms:
  - discharge
  - unenroll
  - terminate
  - program
sources:
  - drivers/hmis/app/graphql/mutations/submit_assessment.rb
  - drivers/hmis/app/graphql/mutations/submit_household_assessments.rb
  - drivers/hmis/app/jobs/hmis/auto_exit_job.rb
  - drivers/hmis/app/models/hmis/hud/validators/exit_validator.rb
  - drivers/hmis/lib/form_data/default/assessments/base_exit.json
  - drivers/hmis/lib/form_data/default/fragments/destination.json
---

You need permission to edit enrollments. The intake assessment must be submitted first, for everyone in the household.

The **Exit Date** is the last day the client stayed in the project or received services. The **Exit Destination** is where they went.

## A client enrolled alone

1. Open the client's enrollment and select **Household**, then **Exit Assessment**.
2. Enter the **Exit Date** and **Exit Destination**, and answer the other questions.
3. Select **Submit**.

## One or more members of a household

1. Open the enrollment of anyone in the household and select **Household**, then **Household Exits**.
2. On the tab of each person who is leaving, fill in the assessment and select **Save Assessment**.
3. Open the **Complete Exit** tab.
4. Choose the members to exit, then select **Submit**.

The head of household can't exit while other members are still enrolled. Exit everyone together, or [change the head of household](../households/change-the-head-of-household.md) first.

## If the exit date isn't accepted

The exit date can't be in the future, before the entry date, or outside the project's operating dates. Most shelter and housing projects also don't allow exit on the entry date.

## Correct or undo an exit

To correct the date or destination, [edit the exit assessment](edit-print-or-delete-an-assessment.md). To reopen the enrollment, delete the exit assessment. You need permission to delete assessments. An enrollment can't be reopened if the client has a newer one in the same project.

## Automatic exits

Your project may be set to exit a household after a period with no contact, of at least 30 days. The enrollment then shows **Auto-Exited**, with the destination "No exit interview completed".

The exit date is based on the household's last contact, not the day HMIS exited them. In night-by-night shelters only [bed nights](../../glossary/bed-night.md) count as contact. In other projects, services, current living situations, assessments and case notes all count.

If you know where the client went, edit the exit assessment to record it.
