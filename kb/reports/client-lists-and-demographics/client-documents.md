---
title: Client Documents report
summary: Shows how many of the files you need each client has on record, and which kinds are missing or out of date.
portals:
  - warehouse
topics:
  - client-documents-report
sources:
  - app/models/grda_warehouse/available_file_tag.rb
  - drivers/client_documents_report/app/controllers/client_documents_report/warehouse_reports/reports_controller.rb
  - drivers/client_documents_report/app/models/client_documents_report/document_exports/report_excel_export.rb
  - drivers/client_documents_report/app/models/client_documents_report/report.rb
  - drivers/client_documents_report/app/views/client_documents_report/warehouse_reports/reports/index.haml
---

## Run the report

The report is empty until you choose at least one required file type.

1. In the **Select Universe** panel, select **Edit**.
2. Under **Required Files**, choose the file types that clients should have.
3. To track other file types separately, choose them under **Optional Files**.
4. Set the **Reporting Period** and any other filters, then select **Save & Update**.

The report opens with the previous calendar year and all project types. [Report filters](../using-reports/report-filters.md) explains the filters that this report shares with others.

## Who is included

Clients are listed if they have an enrollment that matches your filters. The file types you choose don't limit the list, so clients with none of the files are included too.

## Read the results

- **Required Documents** is the number of files the client has of the required types.
- **Optional Documents** is the same for the optional types.
- **All documents** counts files of either kind. A file that is both required and optional is counted once.

The report covers files uploaded to clients in the warehouse. To see which types are missing, use the Excel file.

The reporting period applies to enrollments, not files. A file counts whenever it was added.

## Download the details

Select **Download Report**, then **Excel**. The file adds:

- a column for each file type you chose, with the date of the client's newest file of that type. If it's blank, the client has no file of that type
- a column for each group of file types, with the newest date in the group
- **Newest Entry Date**, the start of the client's most recent enrollment that matches your filters
- **Newest Income from Any Source** and **Newest Total Monthly Income**, from the latest income record on that enrollment
- **Active CAS Match** and **CAS Match Date**, if your installation uses the Coordinated Access System (CAS)
- a column for each cohort you chose under **Cohort Inclusion**, showing whether the client is active on it

The date is the file's effective date, or the date it was added if it has no effective date.

**Cohort Inclusion** only adds columns. To list only the clients on a cohort, use the **Cohorts** filter instead. You can choose only cohorts you have access to.

Your installation can be set to leave names out of the file.
