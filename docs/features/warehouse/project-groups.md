---
sources:
  - app/models/grda_warehouse/project_group.rb
  - app/models/grda_warehouse/project_access_group.rb
  - app/models/concerns/project_membership_history.rb
  - app/models/filters/project_group_filter.rb
  - app/models/filters/system_project_hud_filter.rb
  - app/models/filters/system_project_filter.rb
  - app/controllers/project_groups_controller.rb
  - app/views/project_groups/_form.haml
  - app/jobs/maintain_project_group_lists_job.rb
---

# Project Groups

A project group is a named, maintained list of warehouse projects. Administrators build groups such as "HUD Funded Projects" or "Downtown Shelters" and reuse them across the warehouse: report filters, auto-maintained cohorts, the CAS sync, the Project Data Quality report, and project access grants.

This doc covers the warehouse `GrdaWarehouse::ProjectGroup`. HMIS has its own `Hmis::ProjectGroup`, which isn't covered here.

## Key Concepts

- **Options:** A group stores its definition in `options`, a serialized filter. The options can include projects picked by name, organizations, data sources, project types, and CoC codes. These choices add together: picking one project and the ES project type gives every emergency shelter plus that project. Excluded projects, project types, and CoC codes are removed afterward.
- **Membership:** The group's projects are stored in the `project_project_groups` join table, rebuilt from the options by `ProjectGroup#maintain_projects!`.
- **Maintenance:** `ProjectGroup#maintain_projects!` runs when a group is saved through the project group form. The hourly `MaintainProjectGroupListsJob` calls `ProjectGroup.maintain_project_lists!`, which rebuilds every group so that new projects that match a group's options are added.
- **History:** When a rebuild or import changes a group's projects, `ProjectMembershipHistory#replace_projects!` saves a version of the group with the project IDs before and after, under `member_project_ids`. Versions saved by the hourly job have no user. Deleting or restoring a project also takes it out of its groups or puts it back, but isn't recorded there.
- **Import:** `ProjectGroup.import_csv` creates or replaces groups from a CSV or Excel file. Imported projects replace the group's projects picked by name.

## How Membership Is Resolved

`ProjectGroup#filter` builds a `Filters::SystemProjectHudFilter` from the options. `SystemProjectHudFilter` resolves the options against every project, so who edits a group doesn't change how its options resolve, and resolution doesn't depend on the system user's access being current. The only rule is about confidential projects (a project is confidential when it or its organization has `confidential` set):

- Projects picked by name are added, including confidential ones.
- Organization, data source, project type, and CoC code selections leave confidential projects out.

The form's pickers offer only some of the projects, organizations, and data sources:

- All three must be ones the editor can view.
- Confidential projects are offered only to editors who can both report on confidential projects and view their names. Confidential organizations are offered only to editors who can view confidential names.
- Projects with no project type, or whose organization was deleted, aren't offered to anyone.

Saving the form drops picks it doesn't offer the editor, and the edit page warns when a save would do that. Excluded projects the form doesn't offer are kept, since dropping them would add those projects back. The form shows how many are kept.

The form offers only active CoC codes with at least one project the editor can see. Saving drops an included code the editor isn't offered and keeps an excluded one. The edit page names both.

Included and excluded CoC codes follow each project's current ProjectCoC records, so a project that must always stay out should be excluded by name.

## Using a Group

### In reports

A project group narrows which projects a report covers. It doesn't grant access to them. A report run on a group includes only the group's projects the user can already report on, and `Project.viewable_by` leaves confidential projects out unless the user has `can_report_on_confidential_projects`.

This lets an administrator build one group and assign it to users in different organizations or CoCs, each of whom gets their own slice of the group. If seeing a group widened a report to all of its projects, assigning a group would grant project access, which is not what groups are for. Report filters apply this narrowing (`Filters::FilterBase#effective_project_ids_from_project_groups`), so code that runs a report for a group should leave it to them rather than add back projects the user can't see.

To run a report for a CoC without some of its projects, build a group from the CoC code with those projects excluded. On a HUD report such as the SPM, choose that group and the CoC, and leave data source, organization, and project type blank. Those three add projects, so they can bring the excluded ones back, while the CoC only narrows the selection (`HudFilterBase#effective_project_ids`). On other warehouse reports, choosing the CoC can add projects too (`FilterBase#effective_project_ids`).

The Project Data Quality report is an exception: it keeps one report per group, shared by everyone who can see the group, so it covers all of the group's projects.

### In auto-maintained cohorts

An auto-maintained cohort adds the clients enrolled in its project group's projects (see [Cohorts](./cohorts.md)). `Cohort#maintain` runs with `Filters::SystemProjectFilter`, which resolves the group against every project, so the automation includes enrollments in every project in the group, including confidential ones.

An editor who picks a confidential project into a group decides that its clients belong in any cohort maintained from that group. Anyone who can see the cohort sees those clients, whether or not they can report on the project.

### In the CAS sync

When `cas_available_method` is `project_group`, `boston`, or `active_clients`, the group set in `cas_sync_project_group_id` limits which projects count toward syncing a client to CAS (see [CAS Sync: Active Clients](./cas-sync-active-clients.md)).

## Access

There are two kinds of access to a group, and the admin UI labels both "Project Groups", so the collection type is what tells them apart:

- **Seeing the group:** Adding a group to a Project Groups collection lets users see and pick the group in reports (`ProjectGroup.viewable_by`). It grants no project access.
- **Access to the group's projects:** Adding a group to a Projects collection (`ProjectAccessGroup`) grants access to its projects the same as listing each project, including confidential projects picked into the group.

Editing groups needs `can_edit_project_groups`, or `can_edit_assigned_project_groups` for groups the user is an editor of (`ProjectGroup.editable_by`). Importing needs `can_import_project_groups`.

See [Warehouse Auth Policies](./warehouse-auth-policies.md) and [Warehouse Permissions](./warehouse-permissions.md) for the wider access model.
