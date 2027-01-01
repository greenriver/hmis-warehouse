---
title: Getting started with HMIS access controls
summary: An HMIS access control gives a group of users a set of permissions for a set of projects. It is separate from access to the warehouse.
portals:
  - warehouse
requires_features:
  - hmis
topics:
  - hmis-access-controls
search_terms:
  - ACL
  - privileges
sources:
  - app/models/menu/menu.rb
  - drivers/hmis/app/models/hmis/access_control.rb
  - drivers/hmis/app/models/hmis/access_group.rb
  - drivers/hmis/app/views/hmis_admin/access_controls/_form.haml
  - drivers/hmis/app/views/hmis_admin/access_controls/index.haml
  - drivers/hmis/app/views/hmis_admin/groups/_projects.haml
---

Each access control joins three parts:

| Part | What it sets |
|---|---|
| **Role** | The permissions: what people can do in HMIS |
| **User group** | The people who get those permissions |
| **Collection** | The projects the permissions apply to |

Someone in several user groups gets the access from all of their access controls.

> [!NOTE]
> Roles, user groups and collections in HMIS are separate from the ones in the warehouse, even when they have the same name.

## Set up access

You need permission to administer HMIS. The pages in these steps are also in the menu, under **HMIS Admin**, then **Access**.

1. In [Roles & Permissions](/hmis_admin/roles), create or choose a role with the permissions people need.
2. In [User Groups](/hmis_admin/user_groups), create or choose a group and add the users. To change one person's groups, edit them in [Users](/hmis_admin/users).
3. In [Collections](/hmis_admin/groups), create or choose a collection, then add its projects. You can add them one at a time, or by [data source](../../glossary/data-source.md), organization or [project group](../../glossary/project-group.md).
4. In [Access Controls](/hmis_admin/access_controls), select **Create a new Access Control** and choose the role, collection and user group.

## Example: CoC administrators

This gives administrators at the XX-500 [CoC](../../glossary/continuum-of-care.md) access to its projects.

| Part | Example |
|---|---|
| Role | CoC Administrators |
| User group | Administrators at XX-500 |
| Collection | Projects in XX-500 |

## Example: agency providers

This lets staff at one agency provide services at its projects.

| Part | Example |
|---|---|
| Role | Providers |
| User group | Users at Teal House |
| Collection | Projects at Teal House |
