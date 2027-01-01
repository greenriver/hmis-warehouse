---
title: Getting started with Open Path HMIS access controls
summary: An Open Path HMIS access control gives a group of users a set of permissions for a set of projects.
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
| **Role** | The permissions: what people can do in Open Path HMIS |
| **User group** | The people who get those permissions |
| **Collection** | The projects the permissions apply to |

Someone in several user groups gets the access from all of their access controls.

> [!NOTE]
> Roles, user groups and collections in Open Path HMIS are separate from the ones in the Open Path Warehouse, even when they have the same name.

## Set up access

You need permission to administer Open Path HMIS. The pages in these steps are also in the menu, under **HMIS Admin**, then **Access**.

1. In [Roles & Permissions](/hmis_admin/roles), choose a role, or select **Add Role** to create one. Under **Show/Hide Roles**, make sure the toggle next to the role is on, so that you can see its permissions. Open a category, such as **Client Access**, and select the permissions people need, then select **Save Changes**.

   ![Roles page with one role turned on under Show/Hide Roles, its Client Access category open and the Save Changes button showing](images/hmis-access-controls-1.png)

2. In [User Groups](/hmis_admin/user_groups), create or choose a group and add the users. To change one person's groups, edit them in [Users](/hmis_admin/users).
3. In [Collections](/hmis_admin/groups), open a collection, or select **Add a Collection** to create one. On the collection's page, select **Add / Remove** for the kind of item you want to add. You can add projects one at a time, or by [data source](../../glossary/data-source.md), organization or [project group](../../glossary/project-group.md). Choose the items, then select **Save**.

   ![Page of a new collection, with an Add / Remove button for each of data sources, organizations, projects and project groups](images/hmis-access-controls-2.png)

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
