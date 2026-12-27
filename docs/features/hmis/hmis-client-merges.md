---
sources:
  - drivers/hmis/app/jobs/hmis/merge_clients_job.rb
  - drivers/hmis/app/jobs/hmis/undo_merge_clients_job.rb
  - drivers/hmis/app/models/hmis/client_merge_audit.rb
  - drivers/hmis/app/models/hmis/client_merge_history.rb
---

# HMIS Client Merges

## Overview

Client merging allows users to combine multiple client records that represent the same person into a single client.

When clients are merged:
- One client is selected as the **retained client** (the oldest by `DateCreated`, then by ID)
- Other clients are **soft-deleted**
- Related records are updated to point to the retained client
- Demographics on the retained record are not kept as-is. `MergeClientsJob` calls the same warehouse `ClientCleanup#choose_attributes_from_sources` used for destination-client rollup to select which values to keep (name, SSN, DOB, veteran status, gender, etc).
- An audit trail is maintained

## FAQ (External)

**When you merge records, how is the primary record determined? Can users specify a primary record?**

No. Users cannot choose which record is kept, and they cannot influence how values are selected.

The **oldest** client record is retained (by creation date). That only determines which HMIS client ID survives. It does **not** mean every demographic field from that oldest record is kept.

A separate process chooses the “best” value for each attribute (name, date of birth, SSN, and other demographic fields), based on data quality and other considerations. That logic is the same as the warehouse uses when it rolls several source clients up into one destination client.

All names from the merged clients are kept on the resulting HMIS record. One name is marked primary; other distinct names remain as additional names.

**If I start a merge from a client profile, does that client act as the primary, and do its values override the record I searched for?**

No. Merge behavior is the same regardless of how the merge was started (from a client profile or from the admin tool). The record you are viewing does not automatically win, and searching for a second client does not make that record secondary.

**When merging, which name and demographic information is retained?**

Attribute selection follows the standard warehouse deduplication logic: the “best” value for each field is chosen from all records being merged, based on data quality and other considerations.

If the merged clients had different names, all of those names are preserved on the HMIS record.

**How do I search for a client that has been merged?**

After a merge, the retained HMIS client can still be found by previous HMIS client IDs (the numeric ID shown in HMIS, not the HUD Personal ID). For example, if clients 1 and 2 are merged and client 2 is retained, searching by ID 1 or ID 2 should return client 2. The same is true for names: if the merged clients had different names, searching by either name should find the retained client.

**Why did merging result in duplicate open enrollments in a project?**

A merge moves all current and historical enrollments onto the retained client. That can leave the retained client with two open enrollments in the same project, which is invalid. After merging, the person who performed the merge should review enrollments and close or delete any duplicates.

## Key Concepts

### Related Code

- **Hmis::MergeClientsJob:** `drivers/hmis/app/jobs/hmis/merge_clients_job.rb`
  - Validates all clients are from the same data source
  - Determines client to retain
  - Creates an audit trail
  - Updates the retained client's attributes with "best" values from all merging clients
  - Updates related records to point to retained client
  - Deduplicates related records where applicable
  - Soft-deletes non-retained clients
  - Destroys `WarehouseClient` linking records for deleted clients
  - If CE is enabled, marks the retained client's destination client as dirty
- **Hmis::ClientMergeAudit:** `drivers/hmis/app/models/hmis/client_merge_audit.rb`
  - Stores audit information for each merge operation, including:
    - `pre_merge_state`: JSON storing attributes of clients before merge
    - `pre_merge_mappings`: JSON storing original foreign key values for updated records
- **Hmis::ClientMergeHistory:** `drivers/hmis/app/models/hmis/client_merge_history.rb`
  - Links merge audits to the affected clients
  - Each merge creates one `ClientMergeAudit`, and one or more `ClientMergeHistory` (one per deleted client).
  - **Chain Handling**: When a previously-retained client is later merged into another client, all related `ClientMergeHistory` records are updated to point to the new retained client, preserving the complete merge chain.
- **Hmis::UndoMergeClientsJob:** `drivers/hmis/app/jobs/hmis/undo_merge_clients_job.rb`
  - Manual/support tool (Rails console) to undo a single merge when requested by a customer
  - Not exposed in the UI; may be added later
  - Uses `ClientMergeAudit#pre_merge_mappings` to restore associated records and re-activate the soft-deleted client
  - See the job file header for usage, `dry_run` mode, and limitations

### Related Records involved

The following table lists all record types that are updated during a merge, along with their foreign key field:

| Record Type | Foreign Key Field | Notes |
|------------|-------------------|-------|
| **Enrollments** | `PersonalID` | Not deduplicated - see warning below |
| **Names** (CustomClientName) | `PersonalID` | Deduplicated |
| **Addresses** (CustomClientAddress) | `PersonalID` | Deduplicated |
| **Contact Points** (CustomClientContactPoint) | `PersonalID` | Deduplicated |
| **Custom Data Elements** | `owner_id` | Deduplicated — see below |
| **Files** | `client_id` | |
| **CE Referrals** | `client_id` | |
| **Client Alerts** | `client_id` | Includes expired alerts; not soft-deleted alerts; not deduplicated |
| **Scan Card Codes** | `client_id` | Includes soft-deleted cards |
| **Client Locations** | `client_id` | |
| **MCI IDs** (External IDs) | `source_id` | Deduplicated by value |
| **MCI Unique IDs** (External IDs) | `source_id` | Max 1 per client, extras destroyed |
| **Other External IDs** | `source_id` | Max 1 per remote credential; an extra is deleted with the merged client, and undo does not restore it |
| **Referral Household Members** | `client_id` | Legacy - deduplicated |
| **Disabilities** | `PersonalID` |  |
| **Employment Education** | `PersonalID` | |
| **Events** | `PersonalID` | |
| **Health and DV** | `PersonalID` | |
| **Income Benefits** | `PersonalID` | |
| **Services** | `PersonalID` | |
| **Current Living Situations** | `PersonalID` | |
| **Youth Education Status** | `PersonalID` | |
| **Exits** | `PersonalID` | |
| **Assessments** | `PersonalID` | |
| **Assessment Questions** | `PersonalID` | |
| **Assessment Results** | `PersonalID` | |
| **Custom Assessments** | `PersonalID` | |
| **Custom Case Notes** | `PersonalID` | |
| **Custom Services** | `PersonalID` | |

### Deduplication

Some record types are **deduplicated** during the merge process to avoid having multiple identical records on the retained client:

- **Names**: Duplicate names are identified and removed. The name that matches the chosen “best” name on the Client record is marked primary; other distinct names remain as additional names.
- **Addresses**: Addresses with matching attributes (address_type, line1, line2, city, state, etc.) are deduplicated.
- **Contact Points**: Contact points (phone/email) with matching system and value are deduplicated (case-insensitive)
- **Custom Data Elements**: Only **non-repeating** custom data elements are deduplicated. The newest value (by `DateUpdated`) is kept.
- **MCI IDs**: External IDs with duplicate values are deduplicated.

**Note:** Enrollments and other related records are **not** deduplicated. 
All enrollments from merged clients are preserved on the retained client,
because the merge job doesn't have a straightforward way to determine which one to keep.
If both merged clients have enrollments in the same project that overlap,
post-merge this would be bad data that needs to be cleaned up manually by the user.

### Soft-deleted enrollments that share an EnrollmentID

The unique index `en_en_id_p_id_ds_id` on `Enrollment` covers (`EnrollmentID`, `PersonalID`, `data_source_id`) and includes soft-deleted rows. The merge moves only active enrollments. The retained client can hold a soft-deleted enrollment with the same `EnrollmentID` as an active enrollment on a merged-away client. This happens, for example, when an import receives an enrollment under a new `PersonalID`, inserts it, and soft-deletes the old row. Moving the active enrollment would then violate the index.

Before moving enrollments, `MergeClientsJob` gives each such soft-deleted enrollment a new `EnrollmentID`. Its child records get the same new ID, deleted or not, so they stay attached to it instead of matching the moved enrollment. The child models are `Hmis::Hud::Enrollment.hmis_enrollment_related_classes`. Move-in addresses are not re-keyed: they link to an enrollment by `EnrollmentID` alone, so they stay with the moved enrollment. The original key is stored under `rekeyed_deleted_enrollments` in `pre_merge_mappings`. These updates skip PaperTrail, like the rest of the merge's foreign-key updates.

`UndoMergeClientsJob` restores the original `EnrollmentID` on the enrollment and its children. It does this after the enrollments move back to the restored client, because until then the original key still collides. It looks up the re-keyed enrollment by its own `PersonalID`, because after a chain merge the enrollment can still be on an intermediate client. If another enrollment or child record on that client still holds the original key, the re-keyed enrollment keeps its new key. This happens, for example, when the moved enrollment or one of its children was soft-deleted after the merge, so the undo did not move it back. The original key stays in the merge audit.

Two active enrollments with the same `EnrollmentID` are not handled: the merge fails on the unique index.

### Warehouse Clients and Client Merges

The interaction between HMIS client merges and warehouse clients works as follows:

1. When clients are merged in HMIS, the `WarehouseClient` linking records for the **source clients that are being deleted** are destroyed immediately as part of the merge.
2. The destruction of `WarehouseClient` records may leave some warehouse destination clients without any remaining source clients
3. Later, when the `ClientCleanup` job runs, it soft-deletes warehouse destination clients that no longer have any source clients.

However, note that **destination clients are not necessarily deleted** because:
- A warehouse destination client may have multiple source clients
- Even if one HMIS source client is merged away, the warehouse client remains active if it still has other source clients pointing to it
- Only warehouse clients with no remaining source clients are cleaned up

### Restrictions and merges

- **A merged client is restricted if any source was.** The retained client is marked restricted when any merged client was.
- **Warehouse restrictions carry over.** A warehouse restriction is a row on the destination client, not the HMIS client. Because the merge destroys the deleted clients' `WarehouseClient` links, `MergeClientsJob` restricts the retained client's destination before that happens (linking the client first if needed), and releases destinations left with no other source. If the retained client can't be linked, the merge raises and rolls back.
- **Known gap: lock timeout.** Linking waits only briefly for the duplicate-identification lock. While a full `IdentifyDuplicates` run holds it, a merge that must carry a restriction to an unlinked client rolls back; retry after the run finishes.
- **Undo does not move the restriction back.** The retained destination stays restricted, and the restored client is unrestricted in the warehouse if duplicate identification places it under a different destination.
- **Undo keeps the audit.** It destroys the `ClientMergeHistory` row so the clients no longer appear linked in search, but keeps the `ClientMergeAudit`.
- **Moving a new kind of client-owned record.** Record its prior foreign key in `pre_merge_mappings` and add the key to `ClientMergeAudit::PRE_MERGE_MAPPING_EXPECTED_FIELDS` and a restore step in the undo job, or undo silently skips those records.
