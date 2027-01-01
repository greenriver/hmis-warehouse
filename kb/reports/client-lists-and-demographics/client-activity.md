---
title: Client Activity report
summary: Lists enrolled clients who haven't had recent contact, with their latest activity, to help find people who may have lost touch or need to be exited.
portals:
  - warehouse
topics:
  - client-activity-report
sources:
  - app/models/filters/criteria/filter_for_days_since_contact.rb
  - app/models/grda_warehouse/warehouse_clients_processed.rb
  - drivers/inactive_client_report/app/controllers/inactive_client_report/warehouse_reports/reports_controller.rb
  - drivers/inactive_client_report/app/models/inactive_client_report/document_exports/report_excel_export.rb
  - drivers/inactive_client_report/app/models/inactive_client_report/report.rb
  - drivers/inactive_client_report/app/views/inactive_client_report/warehouse_reports/reports/_report.haml
---

## Who is included

The report starts from clients who are enrolled on the **Report Date** in the projects you chose. **Days Since Contact** then narrows the list, counting back from that date to the client's latest contact.

The report opens with:

- [Coordinated Entry](../../glossary/coordinated-entry.md) projects
- today as the **Report Date**
- 30 to 90 days since contact

The latest contact is worked out from project entries, Coordinated Entry assessments, services and [current living situations](../../glossary/current-living-situation.md).

## Run the report

1. In the **Select Universe** panel, select **Edit**.
2. Set the **Report Date** and **Population by Project Type**.
3. Under **Days Since Contact**, set a minimum, a maximum or both. If you leave both empty, clients are listed whatever the date of their last contact.
4. Set any other filters, then select **Save & Update**.

[Report filters](../using-reports/report-filters.md) explains the filters that this report shares with others.

## Read the results

Clients are listed by last name.

| Column | What it shows |
|---|---|
| **Last Seen** | Projects that recorded a service, a current living situation or a Coordinated Entry event for the client, with dates. Only enrollments open in the past three years count. It can also include a custom service |
| **Ongoing Enrollments** | Projects where the client is still enrolled |
| **Days Homeless in the Last 3 Years** | Days in emergency shelter, safe haven, street outreach and transitional housing at any project, leaving out days when the client was living in permanent housing |
| **Most-Recent Entry Date** | The start of the client's newest enrollment |
| **Most-Recent CE Assessor** | Who recorded the assessment shown under **Most-Recent CE Assessment** |

If you don't have permission to see full dates of birth, you see each client's age today instead.

## Download the list

Select **Download Report**, then **Excel**. The file has every client in the results, not only the page you're on, and adds each client's [warehouse ID](../../glossary/warehouse-client.md) and age. Your installation can be set to leave names and dates of birth out of the file.
