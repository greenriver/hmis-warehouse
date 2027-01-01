---
title: Getting started with Open Path Warehouse access controls
summary: An access control gives a group of users a set of permissions for a set of data. It joins one role, one user group and one collection.
portals:
  - warehouse
requires_features:
  - access_controls
topics:
  - warehouse-access-controls
search_terms:
  - ACL
  - privileges
sources:
  - app/models/access_control.rb
  - app/models/collection.rb
  - app/models/menu/menu.rb
  - app/views/admin/access_controls/_form.haml
  - app/views/admin/access_controls/index.haml
  - app/views/admin/acl_imports/index.haml
---

Access controls decide what each person can see and do in the Open Path Warehouse. Each one joins three parts:

| Part | What it sets |
|---|---|
| **Role** | The permissions: what people can do |
| **User group** | The people who get those permissions |
| **Collection** | The data the permissions apply to, such as projects, reports or cohorts |

Someone in several user groups gets the access from all of their access controls.

> [!NOTE]
> Roles, user groups and collections in the Open Path Warehouse are separate from the ones in Open Path HMIS, even when they have the same name.

## Collection types

Each collection has one type, which decides what it can hold:

| Type | What it can hold |
|---|---|
| **Projects** | Projects, chosen one at a time or by data source, organization, project group or CoC code |
| **Project Groups** | [Project groups](../../glossary/project-group.md) that people can see and choose, such as in a report filter. This type doesn't give access to the projects in the group |
| **Reports** | Reports |
| **Cohorts** | Cohorts |
| **Supplemental Data Sets** | Extra client or enrollment data added to the Open Path Warehouse alongside HMIS data |

## Set up access

You need permission to edit users, roles and collections. The pages in these steps are also in the menu, under **Warehouse Admin**, then **Access**.

1. In [Roles & Permissions](/admin/roles), choose a role, or select **Add Role** to create one. Under **Show/Hide Roles**, turn on the toggle next to the role to see its permissions. Open a category, such as **Cohorts**, and select the permissions people need, then select **Save Changes**.

   ![Roles page with one role turned on under Show/Hide Roles, its Cohorts category open and the Save Changes button showing](images/warehouse-access-controls-1.png)

2. In [User Groups](/admin/user_groups), create or choose a group and add the users. Manage their accounts in [Users](/admin/users).
3. In [Collections](/admin/collections), open a collection, or select **Add a Collection** to create one of the type you need. On the collection's page, select **Add / Remove** for the kind of item you want to add. Choose the items, then select **Save**.

   ![Page of a Projects collection, with an Add / Remove button for each of data sources, organizations, project groups, CoC codes and projects](images/warehouse-access-controls-2.png)

4. In [Access Controls](/admin/access_controls), select **Create a new Access Control** and choose the role, collection and user group.

To set up many at once, upload an Excel file on the [access control import page](/admin/acl_imports). It has a sample file to start from. You can review the changes before you complete the import.

## Example: CoC administrators

This gives administrators at the XX-500 [CoC](../../glossary/continuum-of-care.md) access to its projects.

| Part | Example |
|---|---|
| Role | CoC Administrators |
| User group | Administrators at XX-500 |
| Collection | Projects in XX-500 |

## Example: report viewers

Running reports takes two access controls, because reports and projects go in different collections. Both use the same user group, and a role that can view assigned reports.

**Access control 1: the reports people can run**

| Part | Example |
|---|---|
| Role | Report Viewers |
| User group | Users at XX-500 |
| Collection | Approved Reports |

**Access control 2: the projects those reports can cover**

| Part | Example |
|---|---|
| Role | Report Viewers |
| User group | Users at XX-500 |
| Collection | Projects in XX-500 |
