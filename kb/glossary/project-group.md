---
title: Project group
summary: A named list of projects that can be chosen together, such as in a report filter.
portals:
  - warehouse
sources:
  - app/models/filters/system_project_hud_filter.rb
  - app/models/grda_warehouse/project_group.rb
  - app/models/menu/menu.rb
  - app/views/project_groups/_form.haml
  - drivers/hmis/app/models/hmis/project_group.rb
  - drivers/hmis/app/models/hmis/project_group_criteria.rb
---

In the Open Path Warehouse, a group can be defined by rules based on organization, [project type](project-type.md) or [data source](data-source.md), as well as by naming projects. Projects and project types can also be excluded, and an exclusion applies even to a project that is named. The group's list is updated about every hour, so a project that is new to the Open Path Warehouse and fits the rules is added. A project that is marked confidential, or whose organization is, is added only if it is named.

Choosing a group in a report doesn't give you access to its projects. Most reports include only the ones you already have access to report on. The Project Data Quality report covers every project in the group.

An administrator can use a group to give people access to its projects, including projects added to the group later. Letting people see and choose the group is a separate setting, and doesn't give access to its projects. See [Open Path Warehouse access controls](../administration/access/warehouse-access-controls.md).

If you have permission to edit project groups, the ones you can edit are listed under **Data**, then **Project Groups**. The list shows how many projects each group has and how it is defined.

Open Path HMIS has its own, separate project groups. Their rules can also use [CoC](continuum-of-care.md) codes, and they add confidential projects that fit, even if nobody named them.
