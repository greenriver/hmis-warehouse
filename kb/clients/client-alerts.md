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
sources:
  - drivers/hmis/app/graphql/mutations/create_client_alert.rb
  - drivers/hmis/app/models/hmis/auth_policies/hmis_client_policy.rb
  - drivers/hmis/app/models/hmis/client_alert.rb
---

Staff with permission to view client alerts see them on the client's profile and in enrollments, along with alerts for other household members. They also appear when someone enrolls the client.

You need permission to manage client alerts to create or delete one.

## Create an alert

1. Open the client's profile.
2. In the **Client Alerts** card, select **Create Alert**.
3. Choose an **Alert Priority Level** and write the **Alert Note**.
4. Under **Alert Duration / Expiration**, choose the date it expires. The date can be from tomorrow to about 10 years from now.
5. Select **Create Alert**.

The alert stops appearing on its expiration date.

## Delete an alert

Select the trash icon on the alert, then **Yes, delete Alert**. This can't be undone.

To change an alert, delete it and create a new one.
