---
title: Record a service for a client
summary: Add, change or delete a service in one client's enrollment.
portals:
  - hmis
requires_features:
  - hmis
topics:
  - recording-services
sources:
  - drivers/hmis/app/models/hmis/hud/hmis_service.rb
  - drivers/hmis/app/models/hmis/hud/validators/service_validator.rb
  - drivers/hmis/lib/form_data/default/services/service.json
---

To record the same service for several clients, use [bulk services](bulk-services.md).

You need permission to edit enrollments. If **Services** isn't in the enrollment's menu, the project doesn't record services.

1. Open the client's enrollment and select **Services**.
2. Select **Add Service**.
3. Choose the **Service Type**. The list has the services your project offers.
4. Enter the **Date Provided** and any other details.
5. Select **Add Service**.

From the **Enrollment Overview** page, you can also select **Record Service** under **Quick Actions**.

## Change or delete a service

1. In the enrollment's **Services**, select the service.
2. To change it, make your changes and select **Save Changes**.
3. To delete it, select **Delete**, then **Yes, delete Service**. This can't be undone.

You can't change the service type. If it is wrong, delete the service and add it again.
