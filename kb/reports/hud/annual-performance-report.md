---
title: Annual Performance Report (APR)
summary: The yearly report to HUD on who a CoC-funded project served and how they did, and how to run it, read it and submit it.
portals:
  - warehouse
topics:
  - hud-apr-report
sources:
  - app/controllers/hud_reports/base_controller.rb
  - app/models/filters/hud_filter_base.rb
  - app/models/hud_reports/zip_exporter.rb
  - app/views/hud_reports/_history.haml
  - app/views/hud_reports/_project_filter.haml
  - app/views/hud_reports/_report_form_fields.haml
  - app/views/hud_reports/_reports.haml
  - app/views/hud_reports/_show.haml
  - app/views/hud_reports/_table.haml
  - drivers/hud_apr/app/controllers/hud_apr/apr/apr_concern.rb
  - drivers/hud_apr/app/models/hud_apr/drilldown_presenter.rb
  - drivers/hud_apr/app/models/hud_apr/generators/apr/fy2026/generator.rb
  - drivers/hud_apr/app/models/hud_apr/generators/shared/fy2026/base.rb
  - drivers/hud_apr/app/views/hud_apr/aprs/_all_questions.haml
---

Organizations that receive a grant from HUD's [Continuum of Care (CoC)](../../glossary/continuum-of-care.md) Program submit an APR within 90 days of the end of the grant's operating year. It covers the projects the grant pays for. For the whole community, see [System Performance Measures](system-performance-measures.md).

You can also run it for other projects, to review their data.

## What it covers

- **Data quality:** missing or conflicting data, and how quickly records were entered.
- **People and households served:** totals for the period, and counts for one night in each quarter.
- **Who they are:** age, race and ethnicity, health conditions, domestic violence and [prior living situation](../../glossary/prior-living-situation.md).
- **Income and benefits:** cash income and how it changed, other benefits and health insurance.
- **Length of stay and exits:** time in the project, time before [move-in](../../glossary/move-in-date.md), and where people went.
- **Particular groups:** [veterans](../../glossary/veteran-status.md), [chronically homeless](../../glossary/chronic-homelessness.md) people and youth.

For the full rules, see HUD's *HMIS Programming Specifications* for the CoC APR and ESG CAPER.

## Run the report

Open **Annual Performance Report** from the **HUD Reports** category. [Finding and running reports](../using-reports/finding-and-running-reports.md) explains how to get there and what access you need.

1. Select **Generate New Full APR**. The form starts with the choices from your last APR, so check each one.
2. Choose the dates. Use the grant's operating year if you'll submit the report, or other dates to check progress.
3. Under **CoC Codes**, choose every CoC the project works in. Clients enrolled in other CoCs are left out.
4. Under **Projects to Include**, choose the project in **Projects**. Choosing a project type, data source or [project group](../../glossary/project-group.md) adds all of its projects.
5. Leave the choices under **Limits** empty if you'll submit the report. They can leave out clients or projects.
6. Check the **Included Projects** list, then select **Queue Report**. You get an email when the report is done.

For a joint transitional housing and rapid re-housing grant, run the report once for each of the two projects. HUD takes a separate file for each, in one APR.

> [!WARNING]
> The report includes only projects you have access to report on. If you can't report on one you need, its clients will be missing.

To run one question, select its name on the first page instead of **Generate New Full APR**.

## Read the results

In the list of reports, select the status of a finished report to open it, then select a question. You see only the reports you ran, unless you have permission to view all HUD reports. The list starts with the last six months. To see older ones, select **Filter**. Reports from earlier versions of the APR have their own tabs.

HUD numbers the questions, and skips some numbers. Q6a means question 6, table a. Cells work like a spreadsheet: in table Q6a, cell F2 is column F, row 2, the error rate for names.

**Leavers** left during the period and weren't enrolled at the end of it. **Stayers** were still enrolled on the last day.

Income for stayers comes from their annual assessment. An assessment dated more than 30 days from the anniversary of the [head of household's](../../glossary/head-of-household.md) start date isn't used.

## See the clients behind a number

Select a linked number to list the clients it counts, with their enrollment dates and the data the question uses. You can search the list or select **Download** for an Excel file. You see names only if you have permission to, and your installation can leave them out of the file.

## Submit to HUD

1. Run the full APR. HUD needs a file for every table, even one with no clients.
2. Open the report and select **Download Zip File**.
3. Upload it to [Sage](https://www.sagehmis.info), HUD's website for these reports. HUD's *Sage CoC APR Guidebook* explains how.

The PDF and Excel files under **Download Report** aren't for submitting.

## Similar reports

- **Coordinated Entry APR (CE APR):** for [coordinated entry](../../glossary/coordinated-entry.md) grants. It covers the CoC's whole coordinated entry system.
- **CAPER:** for projects with Emergency Solutions Grants (ESG) funding. It shares many of the APR's questions.

## Why numbers may not match

- **Several projects in one report:** each client is counted once, using their latest enrollment. Separate reports can add up to more.
- **Street outreach:** Question 6 leaves out clients with no [date of engagement](../../glossary/date-of-engagement.md) by the end of the period. Question 7 includes them.
- **Night-by-night shelters:** a client counts only with a [bed night](../../glossary/bed-night.md) or an exit in the period.
- **Project Pass/Fail:** the **APR** button in [that report](../data-quality/project-pass-fail.md) opens an APR with only Question 6. Don't submit it.
