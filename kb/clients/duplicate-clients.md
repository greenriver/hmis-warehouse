---
title: Duplicate clients
summary: Duplicate clients are separate records for the same person. The Open Path Warehouse can match them and combine them into one client, and you can merge or split clients yourself.
portals:
  - warehouse
topics:
  - duplicate-clients
search_terms:
  - deduplicate
  - unmerge
  - combine
sources:
  - app/controllers/admin/de_duplication_controller.rb
  - app/controllers/client_matches_controller.rb
  - app/controllers/clients_controller.rb
  - app/models/grda_warehouse/client_match.rb
  - app/models/grda_warehouse/tasks/identify_duplicates.rb
  - app/models/grda_warehouse/tasks/identify_duplicates_query_matcher.rb
  - app/views/admin/configs/_client_calculations.haml
  - app/views/admin/de_duplication/index.haml
  - app/views/client_matches/index.haml
  - app/views/clients/_match_results.html.haml
  - app/views/clients/_unmerge_form.haml
  - app/views/clients/edit.haml
  - app/views/grda_warehouse/client_matches/_client_match.haml
---

The same person can have a record in more than one HMIS, or more than one record in the same HMIS. The Open Path Warehouse keeps each of these source records and links it to a single [warehouse client](../glossary/warehouse-client.md). Records are duplicates when they describe the same person but are linked to different warehouse clients.

Merging duplicates links their source records to one warehouse client. It doesn't delete or change the source records, and it doesn't merge records in an HMIS. Reports that count each client once usually count warehouse clients, so they count a person with duplicates more than once until the duplicates are merged.

To review, merge or split clients, you need permission to edit clients, and access to the clients themselves.

## Which clients are merged automatically

The Open Path Warehouse can be set to merge clients automatically when at least two of these three are the same:

- First and last name, ignoring capitalization, accents, punctuation and spaces
- Social Security number (SSN), if it is valid
- Date of birth

This applies to new source records and, each night, to clients already in the Open Path Warehouse. When this setting is off, each new source record gets its own warehouse client, even if it matches an existing one.

The Open Path Warehouse also looks each night for clients that are similar but not an exact match. It compares details such as name, SSN, date of birth, race and veteran status, and gives each pair a match score. A higher score means a stronger match. These pairs wait for someone to review them, unless an administrator has set a score above which they are merged automatically.

## Review possible matches

1. In the menu, go to **Clients**, then **Client Search**.
2. Select **Process Duplicates**. The **Match Similar Clients** page opens on the **Candidates** tab. It lists only the pairs where you can search for both clients, so you may see fewer than the number on the tab.

   ![Match Similar Clients page, with two possible matches for one client and the Reject, Defer and Accept buttons below each](images/duplicate-clients-1.png)

3. Compare the **Existing** and **Proposed** records. The mark between them shows what each detail adds to the score:
    - **+** or **++** is evidence that they are the same person.
    - **-** or **--** is evidence that they aren't.
    - **~** is neutral.
    - **=** or **==** means that the detail is identical. Its color shows how strong the evidence is: dark green is strong, light green is weaker and gray is neutral.
4. To see more about either client, select the first characters of the Personal ID under **Existing** or **Proposed**.
5. Choose one:
    - **Accept** merges the proposed record into the existing client.
    - **Reject** leaves the clients separate and moves the pair to the **Rejected** tab. To return it to **Candidates**, select **(undo)** there.
    - **Defer** keeps the pair on the **Candidates** tab, after the pairs that have been deferred fewer times.

**Accept** has no undo. To reverse it, see "Split a client merged by mistake" below.

## Merge clients you've found yourself

The client that you open first is the one that's kept, with its Warehouse ID, the number shown as **Client ID**. The duplicate's notes, files and cohort assignments move to it, and links to the duplicate open it.

1. In the menu, go to **Clients**, then **Client Search**. Open the client that you want to keep, and select the **Merge** tab.

   ![Merge tab for a client, with a search box on the left and one suggested match on the right](images/duplicate-clients-2.png)

2. Find the duplicate under **Suggested Matches**, which lists clients with similar names, or look it up under **Search for a Match** by name, date of birth (`mm/dd/yyyy`), SSN (`xxx-yy-zzzz`) or Warehouse ID.
3. Select the checkbox next to the duplicate's name. If the duplicate has several source records, they are listed below its name, and this checkbox merges all of them.
4. Select the **Merge into** button below the list you chose from. Search results have their own button. The merge starts without asking you to confirm.

A message says which records were merged, and that a rebuild of the client's service history is queued. Reports that use the service history show the change when you run them after the rebuild finishes.

## Split a client merged by mistake

Splitting gives each source record that you select its own new warehouse client, with a new Warehouse ID. If you split off two records for the same person, merge the two new clients afterwards.

1. Open the client and select the **Merge** tab. The split form is at the top if the client has more than one source record.
2. In the **Select** column, choose the source records that belong to someone else. The **Merged** column shows when each record was linked to this client, and by whom.
3. Notes, files, cohort assignments and other items added to the client stay with the original client unless you choose a **Receiver**. To move them, choose one of the records you selected as the **Receiver**, then clear the checkbox for each category that should stay.

   ![Split form with one source record selected as the receiver, and the categories that move with it](images/duplicate-clients-3.png)

4. Select **Split selected records from**, followed by the client's name, and confirm.

Each category moves as a whole, so you can't divide a client's notes between two people. Enrollments aren't in the list, because they always stay with their source record.

A message says which records were split, and the **Merge** tab lists the new client under **Disconnected Clients**. If you split the wrong record, you can merge it again.

## Change what is merged automatically

Each setting is under **Warehouse Admin**, then **Configuration**, and has its own permission.

| To change | Go to | Permission |
|---|---|---|
| Whether clients with two of the three details in common are merged | **Site Config**, then **Automatically de-duplicate and merge clients** | Manage the site configuration |
| The match score at which similar clients are merged | **Client De-Duplication** | Manage automatic client de-duplication |

To merge similar clients by score:

1. On the **Client De-Duplication** page, enter a score in **Auto de-duplication accept threshold**. Each night, pairs with this score or higher are merged without review.
2. Select **Auto de-duplication enabled?**.
3. Select **Set Auto De-Duplication Thresholds**.
