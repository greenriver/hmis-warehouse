---
title: Publishing a public report
summary: How to publish a public report to the web, embed it in a website, replace it with newer numbers and un-publish it.
portals:
  - warehouse
topics:
  - publishing-public-reports
sources:
  - app/models/concerns/warehouse_reports/publish.rb
  - app/models/concerns/warehouse_reports/s3_toolset.rb
  - drivers/public_reports/app/controllers/public_reports/warehouse_reports/public_reports_controller_concern.rb
  - drivers/public_reports/app/models/public_reports/homeless_population.rb
  - drivers/public_reports/app/models/public_reports/report.rb
  - drivers/public_reports/app/models/public_reports/state_dashboard.rb
  - drivers/public_reports/app/views/public_reports/_history.haml
  - drivers/public_reports/app/views/public_reports/_publish.haml
  - drivers/public_reports/app/views/public_reports/_re_publish.haml
---

Running a public report doesn't publish it. You run it, check it, then choose whether to publish.

> [!WARNING]
> Anyone who has the web address of a published report can open it, without logging in. Don't treat the address as private. The report shows charts and totals, not client names or records.

## Publish a report

1. Open the report, choose its filters and select **Queue Report**. You get an email when it's done.
2. In the list of runs, select the status, such as **Completed in 2 minutes**. You see only the reports you ran, unless you have permission to view all reports.
3. Check the filters and every number in the preview. The report includes only projects that the person who ran it can report on. Small counts can identify people.
4. **Folder** is blank on a new run. Leave it blank for the report's main address, or enter a folder and select **Update Folder**.
5. Select **Publish**. If a report is already published at that address, you are asked to confirm that you want to replace it.

Publishing can take a few minutes. Open the report again to see its address and embed code.

## Use folders to publish several versions

Each type of report can have one published version per folder. To keep several, such as one for each CoC, give each its own folder. The folder becomes part of the web address. Use letters, numbers, dashes and underscores.

To change the folder of a published report, un-publish it first. The address changes with the folder, so update any website that embeds the report.

## Embed it in a website

Copy the embed code from the published report and paste it into the HTML of your web page. You can use it on more than one page. Some reports are published as several pages, each with its own address and embed code.

## Update the numbers

A published report is a snapshot. It doesn't change when warehouse data changes.

To publish newer numbers, run the report again. If the old version is in a folder, enter the same **Folder** on the new run and select **Update Folder**. Then select **Publish**. The new run replaces the old version. The address stays the same, so websites that embed the report show the new version. The old run stays in the list and is no longer published.

**Re-Publish** publishes the same numbers again. After changing anything in **Public Report Configuration**, run the report again and publish the new run instead.

## Un-publish a report

Open the published report and select **Un-Publish**. Its public pages are deleted, so the address and any website that embeds it stop showing the report. Remove the embed code from those websites too.

The run stays in the list, and you can publish it again. In the list, **Published?** shows which runs are published, with the folder in parentheses.
