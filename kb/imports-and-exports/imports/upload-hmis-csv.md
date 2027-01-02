---
title: Upload a HUD HMIS CSV file
summary: Add data from an HMIS to the Open Path Warehouse by hand, by uploading its HUD HMIS CSV export to a data source.
portals:
  - warehouse
topics:
  - hmis-csv-upload
sources:
  - app/controllers/uploads_controller.rb
  - app/models/grda_warehouse/upload.rb
  - app/views/data_sources/_imports_card.haml
  - app/views/uploads/_form.haml
  - app/views/uploads/confirm.haml
  - app/views/uploads/index.haml
  - drivers/hmis_csv_importer/app/models/hmis_csv_importer/extensions/grda_warehouse/upload_extension.rb
  - drivers/hmis_csv_importer/app/models/hmis_csv_importer/upload_validity_check.rb
  - drivers/hmis_csv_importer/app/views/hmis_csv_importer/import_logs/_import_log.haml
---

## Before you start

- You need permission to upload HMIS files and to view projects, for the [data source](../../glossary/data-source.md) itself. Access to only some of its projects or organizations isn't enough.
- The data source must allow imports. Its page shows this next to **HUD CSV imports**.
- Export the data from your HMIS as a zip in the HUD HMIS CSV format, without a password. It must include at least `Export.csv`, `Organization.csv` and `Project.csv`.
- An import can change or remove data already in the Open Path Warehouse, as well as add to it. For the projects in the file and the dates that the export covers, records that are missing from the file can be removed. This includes enrollments and their related records, and project records such as funding sources and inventory.

## Upload the file

1. In the menu, go to **Data**, then **Data Sources**.
2. Open the data source.
3. Select **Upload HUD HMIS CSV**.

   ![A data source's page, with the Upload HUD HMIS CSV button outlined in the Imports card](images/upload-hmis-csv-1.png)

4. Choose the zip file.
5. To check the import before it overwrites existing data in the Open Path Warehouse, turn on **Pause for review?**. To review and resume the import, you also need permission to view imports.

   ![Upload form with a file field, the Pause for review option and the Upload Zip button](images/upload-hmis-csv-2.png)

6. If the form shows either of these options, turn on any that you need. Each one has its own permission, so you may not see them.
    - **Are all of the Client Names in Client.csv blank?** replaces every client's first and last name with a placeholder made from their [Personal ID](../../glossary/client-ids.md).
    - **Limit clients to whitelisted projects?** imports only clients who are already in this data source, or who have an enrollment in the file at an allowed project.
7. Select **Upload Zip**.

If the file's SourceID matches the data source, the import is queued and you return to the list of uploads.

## If you're asked to confirm the upload

`Export.csv` contains a SourceID. HUD requires an export from a continuum-operated HMIS to list the [CoC](../../glossary/continuum-of-care.md) codes of that HMIS in it, including every CoC code selected for the export. Exports from other kinds of database can leave it blank, or use it for something else that the sender and receiver agree on.

The Open Path Warehouse compares the SourceID in the file with the Source ID set on the data source, to catch files uploaded to the wrong place. You see a confirmation screen when:

- the SourceID in the file is blank or doesn't match. The whole SourceID is compared, so a file that lists two CoC codes doesn't match a data source set to one of them
- the data source has no Source ID set
- the file is a `.7z` archive that couldn't be read during the upload

Check that the file belongs in this data source:

- Compare **Expected SourceID (from the data source)** with **Observed SourceID (from Export.csv)**.
- Check **Filename**, **SourceName (from Export.csv)** and **Export date range**.

![Confirmation screen with the expected and observed SourceIDs, the pause option and the box for the data source's short name](images/upload-hmis-csv-3.png)

> [!WARNING]
> Data imported into the wrong data source is hard to remove.

Before you confirm, check whether **Pause for review before overwriting the existing warehouse data** is on.

- **If the file is right,** type the data source's short name and select **Confirm and Import**.
- **If it isn't,** select **Cancel**. The file stays in the list of uploads as **Not confirmed**, and isn't imported.

If the right file needs confirming every time, someone with permission to edit the data source can correct its Source ID.

To return to the confirmation screen later, select **Review and confirm** in the list of uploads.

Confirming accepts a SourceID that is blank or different. The exception is a `.7z` archive that couldn't be read: its SourceID is checked during the import, which fails if it doesn't match the one set on the data source.

## If the file is rejected

The upload stops with an error when the file can't be read as a zip archive, or when `Export.csv` is missing or unreadable. Export the data again, or fix the zip, then upload it again.

## Check the import

To open the list of uploads, select **View Uploads** on the data source's page. You only see this button if you also have permission to view imports.

The **Completed In** column shows **processing...**, **failed**, **Stopped**, **Paused for review**, **Resuming...**, or how long the import took. It becomes a link once the Open Path Warehouse has read the files. If you have permission to view imports, select it to see the import's details.

![List of uploads with different statuses in the Completed In column](images/upload-hmis-csv-4.png)

If the import failed while the files were being read, a message at the top of its details says so, and gives the reason if one was recorded. Correct the file, then upload it again.

### If the import is paused

An import can pause even if you didn't turn on **Pause for review?**, when the data source is set to pause for too many errors or changes. A paused import hasn't changed the Open Path Warehouse's data, although the **Imported** row in its details still shows **processing...**.

![Top of a paused import's details, with the Resume Import button next to Paused for review](images/upload-hmis-csv-5.png)

Further down the details, the **Importer Summary** table counts the problems found in each file:

- **Validation Flags** are problems such as a missing veteran status or a response that isn't in HUD's list. The rows are still imported.
- **Error Flags** are problems such as a missing Personal ID or entry date. The rows aren't imported.

To see the message and data for each flagged row, select **Download Error Report**.

> [!WARNING]
> If a later import for the same data source has finished, resuming the paused one can delete records that the later import added. This affects projects that are in both imports, for the dates that the paused import's export covers.

- **To continue the import,** select **Resume Import**.
- **If you don't want the data,** leave the import paused. It isn't written to the Open Path Warehouse unless someone resumes it.

## Stop an import

You need permission to view imports, as well as to upload files.

1. In the list of uploads, once the import's status in the **Completed In** column is a link, select it to open the import's details.
2. Select **Stop Import**.
3. Confirm that you want to stop the import.

You can stop an import only until it starts writing to the Open Path Warehouse. A stopped import leaves existing data unchanged and can't be resumed. To import the data, upload the file again.
