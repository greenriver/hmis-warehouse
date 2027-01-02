---
title: Getting started with Open Path Warehouse access controls
summary: An Open Path Warehouse access control gives a group of users a set of permissions for a set of data.
portals:
  - warehouse
requires_features:
  - access_controls
topics:
  - warehouse-access-controls
search_terms:
  - ACL
  - privileges
  - revoke
  - deactivate
sources:
  - app/controllers/admin/access_controls_controller.rb
  - app/controllers/admin/user_groups_controller.rb
  - app/models/access_control.rb
  - app/models/collection.rb
  - app/models/menu/menu.rb
  - app/views/admin/access_controls/_form.haml
  - app/views/admin/access_controls/index.haml
  - app/views/admin/acl_imports/index.haml
  - app/views/admin/collections/_form.haml
  - app/views/admin/collections/index.haml
  - app/views/admin/roles/_role_manager.haml
  - app/views/admin/user_groups/_form.haml
  - app/views/admin/users/_form_fields.haml
---

Each access control joins three parts:

| Part | What it sets |
|---|---|
| **Role** | The permissions: what people can do in the Open Path Warehouse |
| **User group** | The people who get those permissions |
| **Collection** | The data the permissions apply to, such as projects, reports or cohorts |

Someone in several user groups gets the access from all of their access controls.

Most permissions count only for the items in the collection they're given with. For example, a role with **Can view cohorts** has to be joined to a collection that holds those cohorts. Joined only to a collection of projects, it doesn't let people see any cohorts.

Some administrative permissions aren't limited to the collection. For example, anyone with **Can edit users** can manage every account, whichever collection it was given with.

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

Set up the role, user group and collection in any order, then join them in an access control. You can also reuse ones that already exist. A change to a role, user group or collection affects every access control that uses it. To see which ones those are, select **Filter** in [Access Controls](/admin/access_controls), choose the role, user group or collection, then select **Update Filter**.

A collection has one type, so people who need more than one kind of data need an access control for each. Running reports takes two: one for the reports, and one for the projects that they cover.

When you add people to a user group or create an access control, and that gives them a role with an administrative permission, you're asked to confirm your own password. You aren't asked if you sign in through an outside identity provider. In a role, these permissions are marked **Administrative Permission**.

### Set up a role

1. Open [Roles & Permissions](/admin/roles).
2. To create a role, select **Add Role**, enter a name, then select **Create Role**. You return to the list of roles.
3. Under **Show/Hide Roles**, make sure the toggle next to the role is on, so that you can see its permissions.
4. Open a category, such as **Cohorts**, or use **Search** to find a permission. Select the permissions people need.
5. Select **Save Changes**.

   ![Roles page with one role turned on under Show/Hide Roles, its Cohorts category open and the Save Changes button showing](images/warehouse-access-controls-1.png)

### Set up a user group

Each person needs an active account before you can add them to a user group. Accounts are created in [Users](/admin/users).

Access controls have no effect for someone whose account still uses the older role-based access. In [Users](/admin/users), people who use access controls show **Access Controls Enabled**. To switch someone else, select **Edit Account** next to their name, set **Permission Version** to **Access Controls (modern granular access)**, then select **Update User**. Their access then comes only from access controls, and their older roles and groups stop applying.

1. Open [User Groups](/admin/user_groups).
2. Select a group's name. To create one, select **Add User Group**, then enter a name.
3. In **Users**, choose the people to add.
4. Select **Update User Group**, or **Create User Group** for a new one.

   ![New user group form, with a name entered and two people chosen in Users](images/warehouse-access-controls-2.png)

### Set up a collection

1. Open [Collections](/admin/collections).
2. Select a collection's name. To create one, select **Add a Collection**, choose its type, enter a name, then select **Create Collection and Choose Entities**.
3. On the collection's page, select **Add / Remove** for the kind of item you want to add.

   ![Page of a Projects collection, with an Add / Remove button for each of data sources, organizations, project groups, CoC codes and projects](images/warehouse-access-controls-3.png)

4. Choose the items, then select **Save**.

Adding a [data source](../../glossary/data-source.md), organization, project group or CoC code to a **Projects** collection also gives access to projects that join it later.

Collections with a check mark under **System Collection** in the list, such as **All Cohorts**, are kept up to date automatically. You can use them in an access control, but you can't add or remove items.

### Create the access control

1. Open [Access Controls](/admin/access_controls).
2. Select **Create a new Access Control**.
3. Choose the role, collection and user group.
4. Select **Create Access Control**.

   ![New access control form, with a role, a collection and a user group chosen](images/warehouse-access-controls-4.png)

To check what one person has, select **Edit Account** next to their name in [Users](/admin/users). Their access controls are listed under **Currently Assigned Access Controls**.

### Set up many at once

You can upload roles, users and collections in an Excel file on the [access control import page](/admin/acl_imports), which has a sample file to start from. When the file's status is **Ready for Review**, open it to check the proposed changes, then select **Complete Import**.

> [!WARNING]
> An import can change roles, user groups and accounts that already exist, as well as add new ones. There is no single step to undo it.

## Remove access

- **For one person,** open the group in [User Groups](/admin/user_groups), remove them from **Users**, then select **Update User Group**. They keep any access that they get from other groups.
- **For one person, but only some of the group's projects or other items,** remove them from the group, then add them to a user group whose access controls cover only what they keep.
- **For everyone in the group,** select **Delete** next to the access control in [Access Controls](/admin/access_controls). The role, user group and collection are kept, and so is any access from other access controls.
- **For someone who has left,** open the **Actions** menu next to their name in [Users](/admin/users), then select **De-Activate**. They can no longer sign in to the Open Path Warehouse, or to Open Path HMIS if you use it.

People can also be given access to a cohort or project group on its own edit page. Remove that access on the same page.

## Example: CoC administrators

This gives administrators at the XX-500 [CoC](../../glossary/continuum-of-care.md) access to its projects.

| Part | Example |
|---|---|
| Role | CoC Administrators |
| User group | Administrators at XX-500 |
| Collection | Projects in XX-500 |

## Example: report viewers

This lets people run reports on the projects in XX-500. Both access controls use the same user group, and a role with **Can view assigned reports**.

**Access control 1: the reports people can run**

| Part | Example |
|---|---|
| Role | Report Viewers |
| User group | Users at XX-500 |
| Collection | Approved Reports |

To give access to every report of one kind, use a system collection. **All HUD Reports** has the HUD reports, except the HOPWA CAPER, which you add to a collection of your own. **All HMIS Reports** has the reports that aren't HUD reports.

**Access control 2: the projects those reports can cover**

| Part | Example |
|---|---|
| Role | Report Viewers |
| User group | Users at XX-500 |
| Collection | Projects in XX-500 |
