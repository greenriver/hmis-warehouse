---
title: Duplicate clients
summary: Duplicate clients are separate records for the same person. The warehouse can match them and combine them into one client.
portals:
  - warehouse
topics:
  - duplicate-clients
search_terms:
  - deduplicate
  - unmerge
sources:
  - app/controllers/client_matches_controller.rb
  - app/models/grda_warehouse/client_match.rb
  - app/models/grda_warehouse/tasks/identify_duplicates.rb
  - app/models/grda_warehouse/tasks/identify_duplicates_query_matcher.rb
  - app/views/grda_warehouse/client_matches/_client_match.haml
---

The same person can have a record in more than one HMIS, or more than one record in the same HMIS. The warehouse keeps each of these source records and links it to a single [warehouse client](../glossary/warehouse-client.md). Records are duplicates when they describe the same person but are linked to different warehouse clients.

Merging duplicates links their source records to one warehouse client. It doesn't delete the source records.

## Exact matches

Your installation can be set to match clients automatically when at least two of these three are the same:

- First and last name, ignoring capitalization, accents and punctuation
- Social Security number, if it is valid
- Date of birth

This applies to new clients and, each night, to clients already in the warehouse.

When this setting is off, each new client gets its own warehouse client, even if it matches an existing one.

## Possible matches

The warehouse also looks for clients that are similar but not an exact match. It compares details such as name, Social Security number, date of birth, race and veteran status, and gives each pair a match score. A higher score means a stronger match.

An administrator can set score thresholds so that the strongest matches are accepted, and the weakest rejected, automatically each night. This is a separate setting from exact matching.

## Review possible matches

People review the remaining pairs on the **Match Similar Clients** page. If you can edit clients, open it with **Process Duplicates** on the client search page. For each pair on the **Candidates** tab, choose one:

- **Accept** merges the proposed record into the existing client.
- **Reject** keeps them separate. To change your mind, select **(undo)** on the **Rejected** tab.
- **Defer** leaves the pair for later and moves it down the list.

If clients were merged by mistake, someone who can edit clients can split them from the client's edit page.
