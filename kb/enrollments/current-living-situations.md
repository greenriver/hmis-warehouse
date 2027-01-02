---
title: Record a current living situation
summary: Record where a client is staying on a given date during an enrollment. Current living situation is often shortened to CLS.
portals:
  - hmis
requires_features:
  - hmis
topics:
  - current-living-situations
search_terms:
  - outreach contact
  - encounter
sources:
  - drivers/hmis/app/models/hmis/reminders/reminder_generator.rb
  - drivers/hmis/lib/form_data/default/records/current_living_situation.json
---

You need permission to edit enrollments. If **Current Living Situations** isn't in the enrollment's menu, the project doesn't collect them.

1. Open the client's enrollment and select **Current Living Situations**.
2. Select **Add Current Living Situation**.
3. Enter the **Information Date**, the date the information was true, and the **Current Living Situation**. More fields may appear, depending on your answer and the project.
4. Select **Save**.

Add a new record each time instead of changing the last one, so that HMIS keeps the history.

## Reminders

In coordinated entry projects, **Household Tasks** on the **Enrollment Overview** page shows **Record Current Living Situation** when the head of household or an adult has none recorded, or none in the last 90 days.

## Correct or delete a record

1. Select the record.
2. To correct it, select **Edit**, make your changes and select **Save**.
3. To delete it, select **Delete**, then **Yes, delete Current Living Situation**. This can't be undone.
