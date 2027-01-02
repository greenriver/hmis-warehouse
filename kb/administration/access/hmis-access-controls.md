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
  - revoke
  - deactivate
sources:
  - app/models/menu/menu.rb
  - drivers/hmis/app/models/hmis/access_control.rb
  - drivers/hmis/app/models/hmis/access_group.rb
  - drivers/hmis/app/models/hmis/project_group.rb
  - drivers/hmis/app/models/hmis/role.rb
  - drivers/hmis/app/views/hmis_admin/access_controls/_form.haml
  - drivers/hmis/app/views/hmis_admin/access_controls/index.haml
  - drivers/hmis/app/views/hmis_admin/groups/_projects.haml
  - drivers/hmis/app/views/hmis_admin/user_groups/_form.haml
  - drivers/hmis/app/views/hmis_admin/users/edit.haml
---

Each access control joins three parts:

| Part | What it sets |
|---|---|
| **Role** | The permissions: what people can do in Open Path HMIS |
| **User group** | The people who get those permissions |
| **Collection** | The projects the permissions apply to |

Someone in several user groups gets the access from all of their access controls.

Some administrative permissions aren't limited to the collection's projects. For example, anyone with **Can administer hmis** can manage access for every project, whichever collection it was given with.

> [!NOTE]
> Roles, user groups and collections in Open Path HMIS are separate from the ones in the Open Path Warehouse, even when they have the same name.

## Set up access

You need permission to administer Open Path HMIS. The pages in these steps are also in the menu, under **HMIS Admin**, then **Access**.

Set up the role, user group and collection in any order, then join them in an access control. You can also reuse ones that already exist. A change to a role, user group or collection affects every access control that uses it. To see which ones those are, select **Filter** in [Access Controls](/hmis_admin/access_controls), choose the role, user group or collection, then select **Update Filter**.

Each person needs an active account before you can add them to a user group. Accounts are created in the Open Path Warehouse's own [Users](/admin/users) page, which needs permission to edit users.

### Set up a role

1. Open [Roles & Permissions](/hmis_admin/roles).
2. To create a role, select **Add Role**, enter a name, then select **Create Role**. You return to the list of roles.
3. Under **Show/Hide Roles**, make sure the toggle next to the role is on, so that you can see its permissions.
4. Open a category, such as **Client Access**, or use **Search** to find a permission. Select the permissions people need.
5. Select **Save Changes**.

   ![Roles page with one role turned on under Show/Hide Roles, its Client Access category open and the Save Changes button showing](images/hmis-access-controls-1.png)

Some permissions have no effect unless the person has others for the same project, from this role or another. For example, **Can edit enrollments** also needs **Can view enrollment details**, **Can view project** and **Can view clients**. To see client names, they also need **Can view client name**.

To enroll clients in a project, people need **Can enroll clients** as well as **Can edit enrollments**. To add clients who aren't in Open Path HMIS yet, they also need **Can edit clients**.

### Set up a user group

1. Open [User Groups](/hmis_admin/user_groups).
2. Select a group's name. To create one, select **Add User Group**, then enter a name.
3. In **Users**, choose the people to add.
4. Select **Update User Group**, or **Create User Group** for a new one.

To change one person's groups, select **Edit Account** next to their name in the Open Path HMIS [Users](/hmis_admin/users) page. Change their **User Groups**, then select **Update User**.

### Set up a collection

1. Open [Collections](/hmis_admin/groups).
2. Select a collection's name. To create one, select **Add a Collection**, enter a name, then select **Create Collection**.
3. On the collection's page, select **Add / Remove** for the kind of item you want to add. You can add projects one at a time, or by [data source](../../glossary/data-source.md), organization or project group.

   ![Page of a new collection, with an Add / Remove button for each of data sources, organizations, projects and project groups](images/hmis-access-controls-2.png)

4. Choose the items, then select **Save**.

Adding a data source, organization or project group also gives access to projects that join it later. New projects that fit a project group's rules are added to it about every hour.

The project groups are the ones in Open Path HMIS, under **HMIS Admin**, then **Data**, then [Project Groups](/hmis_admin/project_groups). A project group can include every project in a [CoC](../../glossary/continuum-of-care.md), by its CoC code.

### Create the access control

1. Open [Access Controls](/hmis_admin/access_controls).
2. Select **Create a new Access Control**.
3. Choose the role, collection and user group.
4. Select **Create Access Control List**.

   ![New access control form, with a role, a collection and a user group chosen](images/hmis-access-controls-3.png)

To check what one person has, select **Edit Account** next to their name in [Users](/hmis_admin/users). Their access controls are listed under **Currently Assigned Access Controls**. Each row shows the user group, role and collection.

## Remove access

- **For one person,** open the group in [User Groups](/hmis_admin/user_groups), remove them from **Users**, then select **Update User Group**. They keep any access that they get from other groups.
- **For everyone in the group,** select **Delete** next to the access control in [Access Controls](/hmis_admin/access_controls). The role, user group and collection are kept, and so is any access from other access controls.
- **For someone who has left,** if you have permission to edit users, open the **Actions** menu next to their name in the Open Path Warehouse's [Users](/admin/users) page, then select **De-Activate**. They can no longer sign in to Open Path HMIS or the Open Path Warehouse.

## Example: CoC administrators

This gives administrators at the XX-500 CoC access to its projects.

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
