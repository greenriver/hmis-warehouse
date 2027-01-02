---
title: System Performance Measures (SPMs)
summary: HUD's seven measures of how well a community's homeless services work together as one system, and how to run the report and read it.
portals:
  - warehouse
topics:
  - hud-spm-report
sources:
  - app/controllers/hud_reports/base_controller.rb
  - app/models/filters/hud_filter_base.rb
  - app/views/hud_reports/_report_form_fields.haml
  - app/views/hud_reports/_reports.haml
  - app/views/hud_reports/_table.haml
  - drivers/hud_spm_report/app/controllers/hud_spm_report/base_controller.rb
  - drivers/hud_spm_report/app/models/hud_spm_report/adapters/service_history_enrollment_filter.rb
  - drivers/hud_spm_report/app/models/hud_spm_report/generators/fy2026/generator.rb
  - drivers/hud_spm_report/app/models/hud_spm_report/generators/fy2026/hdx_upload.rb
  - drivers/hud_spm_report/app/models/hud_spm_report/generators/fy2026/measure_one.rb
  - drivers/hud_spm_report/app/models/hud_spm_report/generators/fy2026/measure_two.rb
  - drivers/hud_spm_report/app/models/hud_spm_report/generators/fy2026/measure_three.rb
  - drivers/hud_spm_report/app/models/hud_spm_report/generators/fy2026/measure_four.rb
  - drivers/hud_spm_report/app/models/hud_spm_report/generators/fy2026/measure_five.rb
  - drivers/hud_spm_report/app/models/hud_spm_report/generators/fy2026/measure_six.rb
  - drivers/hud_spm_report/app/models/hud_spm_report/generators/fy2026/measure_seven.rb
  - drivers/hud_spm_report/app/views/hud_spm_report/cells/_list.haml
  - drivers/hud_spm_report/app/views/hud_spm_report/spms/_all_questions.haml
  - drivers/hud_spm_report/app/views/hud_spm_report/spms/show.haml
---

Each [Continuum of Care (CoC)](../../glossary/continuum-of-care.md) reports these measures to HUD. They cover the CoC's projects together, not one project at a time.

## The seven measures

- **Measure 1:** how long people are homeless, as an average and a median number of days. Table 1a uses the dates recorded in projects. Table 1b adds time before entry that clients reported, and time in permanent housing projects before [move-in](../../glossary/move-in-date.md).
- **Measure 2:** how many people who left for a [permanent destination](../../glossary/permanent-destination.md) became homeless again within 6, 12 and 24 months. It follows people who left two years before the report period.
- **Measure 3:** how many people were homeless, from the [Point-in-Time (PIT) count](../../glossary/point-in-time-count.md) and from a full year of shelter, safe haven and transitional housing data.
- **Measure 4:** how many adults increased their income. It covers only CoC-funded projects.
- **Measure 5:** how many people became homeless for the first time, meaning they weren't in a shelter, safe haven, transitional housing or permanent housing project in the 24 months before.
- **Measure 6:** homelessness prevention and housing placement for people in Category 3 of HUD's homeless definition. It covers only CoC-funded projects that HUD has approved to serve them. HUD's FY 2026 instructions say no CoC is required to report it, and the warehouse leaves it blank.
- **Measure 7:** how many people left street outreach for housing, shelter or certain other places, left other projects for permanent housing, or kept their permanent housing.

For the full rules, see HUD's *System Performance Measures Programming Specifications*.

## Run the report

Open **System Performance Measures** from the **HUD Reports** category. [Finding and running reports](../using-reports/finding-and-running-reports.md) explains how to get there and what access you need.

1. Select **Generate New Report**.
2. Choose the dates. HUD's reporting period is October 1 to September 30, but you can use other dates to check progress.
3. Under **CoC Codes**, choose one CoC. The file for HUD can't be made for several.
4. Under **Projects to Include**, choose every emergency shelter, safe haven, transitional housing, street outreach and permanent housing [project type](../../glossary/project-type.md). The report ignores other types.
5. Leave the choices under **Limits** empty for a report you'll submit. They can leave out clients or projects.
6. Check the **Included Projects** list, then select **Queue Report**. You get an email when the report is done.

> [!WARNING]
> The report includes only projects you have access to report on. If you can't report on all of the CoC's projects, the numbers will be incomplete.

To run one measure, select its name on the first page instead of **Generate New Report**.

## Read the results

In the list of reports, select the status of a finished report to open it, then select a measure. You see only the reports you ran, unless you have permission to view all HUD reports. The list starts with the last six months. To see older ones, select **Filter**. If a report's data has been archived, open it and select **Reload Report from Archived Data**.

Some cells are blank on purpose:

- **Previous FY** and **Difference** columns. HUD fills in the earlier year itself.
- Table 3.1, which is for the PIT count your CoC already submitted.

In Measure 2, the three time ranges are separate. Someone who returned within 6 months isn't also in the 6 to 12 month column. The last columns give the total for two years.

## See the clients behind a number

Select a linked number to list the clients it counts, with their projects and dates. You can search the list, or select **Download** for an Excel file. You see names only if you have permission to, and your installation can leave them out of the file.

## Submit to HUD

Run all of the measures together for one CoC, then open the report and select **Download HDX 2.0 File**. HDX 2.0 is the HUD website that accepts the SPMs. The file doesn't include the PIT count.

## Why other reports differ

Reports run at different times can differ because the data has changed. These two also use the SPM calculations, but their numbers may not match this report:

- [System Performance Measures by Sub-Population](../performance/spms-by-sub-population.md) covers Measures 1, 2 and 7 only, and splits them by household type and other groups.
- [CoC Performance Measurement](../performance/coc-performance-measurement.md) covers the year up to the end date you choose, adds measures that aren't SPMs, and may include projects you can't report on yourself.
