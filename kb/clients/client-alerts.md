---
title: Create and delete client alerts
summary: An alert is a short note that other staff see when they work with a client.
portals:
  - hmis
requires_features:
  - hmis
topics:
  - client-alerts
search_terms:
  - flag
  - warning
  - edit
  - remove
sources:
  - drivers/hmis/app/graphql/mutations/create_client_alert.rb
  - drivers/hmis/app/graphql/mutations/delete_client_alert.rb
  - drivers/hmis/app/models/hmis/auth_policies/hmis_client_policy.rb
  - drivers/hmis/app/models/hmis/client_alert.rb
  - drivers/hmis/lib/form_data/static/client_alert.json
---

To create or delete an alert, you need permission to manage client alerts. If you don't see **Create Alert** or the trash icon, you don't have that permission for the client.

## Create an alert

1. Open the client's profile.
2. In the **Client Alerts** card, select **Create Alert**.
3. Choose an **Alert Priority Level**: high, medium or low. High priority alerts are listed first.
4. Write the **Alert Note**.
5. Under **Alert Duration / Expiration**, choose the date it expires. The date can be from tomorrow to about 10 years from now.

   ![Create Alert form with a high priority level, a note and an expiration date filled in](images/client-alerts-1.png)

6. Select **Create Alert**. The alert appears in the **Client Alerts** card.

The alert shows your name, and the dates it was created and expires. It stops appearing at the start of its expiration date.

## Delete an alert

You can delete any alert on the client, including ones that other staff created.

On the client's profile or the **Enrollment Overview** page, select the trash icon on the alert, then **Yes, delete Alert**. This can't be undone.

![Client Alerts card with one high priority alert, and the trash icon at its top right outlined](images/client-alerts-2.png)

To change an alert, delete it and create a new one.

## Where alerts appear

Staff see a client's alerts if they have permission to view client alerts in any project where the client has an enrollment, including a past one. If the client has no enrollments, having the permission in any project is enough.

Alerts appear:

- on the client's profile, in the **Client Alerts** card
- on the **Enrollment Overview** page, in the **Household Alerts** card, along with alerts for other household members
- when someone enrolls the client
- when someone splits or joins households, at the step to choose who moves
- when someone selects **Assign** or **Enroll + Assign** next to the client in **Bulk Services** or **Bed Nights**. Recording a service for several selected clients at once doesn't show their alerts.
