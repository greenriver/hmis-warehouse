---
title: Upload a HUD HMIS CSV file
summary: Add data from an HMIS to the warehouse by hand, by uploading its HUD HMIS CSV export to a data source.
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
---

## Before you start

- You need permission to upload HMIS files, and access to the [data source](../../glossary/data-source.md).
- The data source must allow imports. Its page shows this next to **HUD CSV imports**.
- Export the data from your HMIS as a zip in the HUD HMIS CSV format. It must include at least `Export.csv`, `Organization.csv` and `Project.csv`.

## Upload the file

1. In the menu, go to **Data**, then **Data Sources**, and open the data source.
2. Select **Upload HUD HMIS CSV**.
3. Choose the zip file.
4. To check the import before it overwrites existing warehouse data, turn on **Pause for review?**.
5. Select **Upload Zip**.

If the file's SourceID matches the data source, the import is queued and you return to the list of uploads.

## If you're asked to confirm the upload

`Export.csv` contains a SourceID that identifies the HMIS the data came from. The warehouse compares it with the Source ID set on the data source, to catch files uploaded to the wrong place. You see a confirmation screen when:

- the SourceID in the file is blank or doesn't match
- the data source has no Source ID set
- the file is a `.7z` archive that couldn't be read during the upload

Compare the file's details with the data source.

> [!WARNING]
> Data imported into the wrong data source is hard to remove.

- **If the file is right,** type the data source's short name and select **Confirm and Import**.
- **If it isn't,** select **Cancel**. The file stays in the list of uploads as **Not confirmed**, and isn't imported.

To return to the confirmation screen later, select **Review and confirm** in the list of uploads.

Confirming accepts a SourceID that is blank or different. The exception is a `.7z` archive that couldn't be read: its SourceID is checked during the import, which fails if it doesn't match the one set on the data source.

## If the file is rejected

The upload stops with an error when the file can't be read as a zip archive, or when `Export.csv` is missing or unreadable. Export the data again, or fix the zip, then upload it again.

## Check the import

The **Completed In** column in the list of uploads shows **processing...**, **failed**, **Paused for review**, or how long the import took. If you have permission to view imports, select it to see the import's details once they're available.

To continue a paused import, open its details and select **Resume Import**.
