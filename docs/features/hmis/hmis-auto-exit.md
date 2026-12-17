---
sources:
  - drivers/hmis/app/jobs/hmis/auto_exit_job.rb
  - drivers/hmis/app/models/hmis/enrollment_exit_creator.rb
  - drivers/hmis/app/models/hmis/project_auto_exit_config.rb
  - drivers/hmis/app/models/hmis/project_config.rb
  - drivers/hmis/app/models/hmis/closed_project_enrollments_exiter.rb
  - drivers/hmis/app/graphql/mutations/exit_closed_project_enrollments.rb
---

# HMIS Auto-Exit

This doc covers Auto-Exit (`Hmis::AutoExitJob`) and the closed-project exit (`Hmis::ClosedProjectEnrollmentsExiter`). Both exit whole households through `Hmis::EnrollmentExitCreator`.

## Overview

Auto-Exit exits household enrollments that have had no contact with a project for a configured number of days. It is a nightly job (`driver:hmis:auto_exit`, scheduled in `config/schedule.rb`) that runs `Hmis::AutoExitJob` across all HMIS projects.

- **Configuration:** `Hmis::ProjectAutoExitConfig` (`Hmis::ProjectConfig` with `config_type` `AUTO_EXIT`) stores `length_of_absence_days`, which must be at least 30. `Hmis::ProjectConfig.detect_best_config_for_project` picks the most specific config: project, then organization, then project type. The job skips entirely when no config exists.
- **Who is exited:** `Hmis::AutoExitJob` decides who to exit and the exit date. It works per household, skips households with incomplete (WIP) enrollments or an active CE referral, and finds each member's most recent contact. Night-by-Night Emergency Shelters only consider bed nights and entry date.
- **How they are exited:** `Hmis::EnrollmentExitCreator` creates the Exit record and an associated Exit Assessment for every open household member. The closed-project exit (see [Exiting every household when a project closes](#exiting-every-household-when-a-project-closes)) and `BulkVoider` reuse it.
- **HUD guidance:** HUD only specifies auto-exit for Night-by-Night shelters: exit after a community-set length of absence (e.g. 90 days), Exit Date the day after the last bed night, Destination "No exit interview completed" (FY2026 Data Standards Manual 2.02 and 3.11). Other project types, household-level exits, and the 30-day minimum are Open Path decisions.

## Support reference

> This section explains Auto-Exit for support staff and HMIS administrators, in plain language with no code details. Use it to answer customer questions about why a household was or wasn't auto-exited and how the exit date was chosen.

Auto-Exit closes enrollments for households that have had no recorded contact with a project for a set number of days. It runs automatically every night for every project with Auto-Exit turned on.

### When a household is exited

An administrator turns on Auto-Exit and sets a **Length of Absence**, which must be at least 30 days. The setting can apply to:

- a single project
- every project in an organization
- every project of a given project type

If more than one setting applies, the most specific one wins: project first, then organization, then project type.

A household is exited when its most recent contact is at least the Length of Absence days ago. Auto-Exit treats the household as a unit:

- If **any** member has recent contact, **nobody** in the household is exited.
- Otherwise **every** open member is exited on the same exit date.

A household is never auto-exited if:

- any member's enrollment is incomplete (for example, an intake that hasn't been submitted yet)
- any member's enrollment is the source or target of an active Coordinated Entry referral

### What counts as contact

Which records count depends on whether the project is a Night-by-Night Emergency Shelter. Deleted records never count.

| Record | Night-by-Night Emergency Shelter | All other projects |
| --- | --- | --- |
| Bed Night service | Yes | Yes |
| Any other HUD service | No | Yes |
| Custom service | No | Yes |
| Current Living Situation | No | Yes |
| Assessment of any kind (HUD or Custom), including drafts | No | Yes |
| Case note (with a date) | No | Yes |
| Project Start (entry) date | Yes, when there are no Bed Nights | Yes |

Files and any other records do not count as contact for any project.

### How the exit date is chosen

The exit date starts as the date of the household's most recent contact. It moves one day later in either of these cases:

1. **The most recent contact is a Bed Night.** A Bed Night means the client stayed that night, so the exit is the next morning. This applies in any project where Bed Nights are recorded.
2. **The exit date would be the same as the Project Start date in a project that doesn't allow same-day exits.** HUD treats same-day exits in residential projects as a data quality error, so the exit moves to the next day.

The exit date never moves more than one day. A Bed Night on the Project Start date gives an exit the next day, not two days later.

#### Projects that allow same-day exits

| Project type | Same-day exit allowed? |
| --- | --- |
| Emergency Shelter (Entry/Exit and Night-by-Night) | No |
| Transitional Housing | No |
| Safe Haven | No |
| Permanent Supportive Housing and other Permanent Housing | No |
| Rapid Re-Housing (housing and services) | No |
| Rapid Re-Housing (services only) | Yes |
| Street Outreach | Yes |
| Services Only, Coordinated Entry, Day Shelter, Homelessness Prevention, Other | Yes |

### What gets recorded

For each exited member, Auto-Exit records:

- an exit on the chosen exit date, with Destination "No exit interview completed"
- an exit assessment dated the exit date
- a marker showing the exit was made by Auto-Exit
- the release of any unit assigned to the member

### Things to know

- **Same-day ties:** if two records share the most recent date and one is a Bed Night, the Bed Night is used and the exit moves to the next day. When the tied records belong to different household members, the system may use either member's record, so the date may or may not move. If a Bed Night and another HUD service share the most recent date, either may be used.
- **Members who started later:** the same-day-exit rule only looks at the Project Start of the member whose record set the date. In a shelter, another member whose Project Start falls on the exit date can end up with the same entry and exit date.
- **No other date checks:** the exit date isn't compared against the project's operating end date or any funder rules.

## Exiting every household when a project closes

When a project closes, every enrollment still open on it should be exited on the project's operating end date. Auto-Exit doesn't do this, because it picks each household's exit date from its last contact and ignores the end date. `Hmis::ClosedProjectEnrollmentsExiter` exits them instead. A user starts it with the `exitClosedProjectEnrollments` mutation.

- **Who can run it:** `HmisProjectPolicy#can_exit_closed_project_enrollments?`, which requires both `can_edit_project_details` and `can_edit_enrollments` at the project. The frontend reads it from `ProjectAccess.canExitClosedProjectEnrollments`.
- **Which projects:** only a project whose operating end date is on or before today (`Hmis::ClosedProjectEnrollmentsExiter.project_closed?`). For any other project, the mutation returns a validation error.
- **What it records:** for each household, `Hmis::EnrollmentExitCreator` exits every open member on the operating end date with Destination "No exit interview completed", creates the exit assessment, and releases units. The exits are attributed to the user who ran it. `Exit.auto_exited` is left blank, so these exits aren't marked as Auto-Exit.
- **Skipped households:** a household is left open when any member meets a reason in `Hmis::ClosedProjectEnrollmentsExiter::SKIP_REASONS`. The mutation returns one entry for each open, complete enrollment in a skipped household, with the enrollment's `id`, its client's `id`, and the household's reason, but no client names. Incomplete enrollments aren't listed. The frontend uses the two ids to link each entry to its enrollment. Unlike Auto-Exit, it never moves the exit date. A member who entered after the end date, or on it in a project that doesn't allow same-day exits, causes the household to be skipped.
- **Enrollments with no HouseholdID:** an open enrollment whose HouseholdID is null or blank is skipped on its own, because the rest of its household can't be found. The app always generates a HouseholdID, but imported data may lack one when the `FixBlankHouseholdIds` import cleanup isn't enabled for the data source.
- **Failures and reruns:** each household is exited in its own transaction. If a household's exit fails validation (`ActiveRecord::RecordInvalid`), the error goes to Sentry, the household is skipped, and the run continues. Any other error stops the run, but households already exited stay exited. A rerun is safe, because exited households are no longer open.
- **One run at a time:** a run holds a per-project advisory lock. A second run on the same project while the first is going exits nothing and returns an error. This lock is separate from the `Hmis::AutoExitJob` lock.
- **Runs in the request:** the exit runs inside the GraphQL request, not in a background job.

### Support reference

> This section explains the closed-project exit for support staff and HMIS administrators, in plain language with no code details.

A user with permission to edit both the project's details and its enrollments can exit every household still open on a closed project. The project must have an operating end date that is today or earlier.

Every open member of each household is exited on the project's operating end date, with Destination "No exit interview completed" and an exit assessment. Any assigned unit is released. The exit is recorded as made by the user who ran it, not by Auto-Exit.

An enrollment with no Household ID is left open and listed. This can happen with imported data.

A household is left open if any member meets one of the reasons below. Each of the household's open enrollments is then listed by its Enrollment ID, with the reason and a link to the enrollment. An incomplete enrollment isn't listed itself, but the other enrollments in its household are.

The reasons are that a member:

- has an incomplete enrollment (for example, an intake that hasn't been submitted yet)
- entered the project after its operating end date
- entered on the operating end date, in a project that doesn't allow same-day exits (see [Projects that allow same-day exits](#projects-that-allow-same-day-exits))
- has an enrollment that is the source or target of an active Coordinated Entry referral
- has an exit that couldn't be saved

Fix the listed enrollments by hand, or resolve the reason and run the exit again. Running it again only affects households that are still open.
