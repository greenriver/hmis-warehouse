---
title: Project group
summary: A named list of projects that can be chosen together, such as in a report filter.
portals:
  - warehouse
sources:
  - app/models/grda_warehouse/project_group.rb
  - app/models/grda_warehouse/project_access_group.rb
  - app/views/project_groups/_form.haml
  - drivers/hmis/app/models/hmis/project_group.rb
---

A group can be defined by rules, such as an organization or a [project type](project-type.md), as well as by naming projects. Its list is updated regularly, so a new project that fits the rules is added.

The warehouse and HMIS have separate project groups.

Choosing a group in a report doesn't give you access to its projects. Most reports include only the ones you already have access to report on. The [Project Data Quality report](../reports/data-quality/project-data-quality.md) is an exception: a report on a group covers all of its projects.

Adding a group to a collection of projects does give people access to them. See [warehouse access controls](../administration/access/warehouse-access-controls.md).
