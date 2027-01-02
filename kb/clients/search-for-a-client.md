---
title: Search for a client in Open Path HMIS
summary: Find a client by name, date of birth, Social Security number (SSN) or ID. Search before you add someone, so they don't end up with two records.
portals:
  - hmis
requires_features:
  - hmis
topics:
  - finding-clients
search_terms:
  - look up
  - quick search
  - missing
  - DOB
sources:
  - app/models/client_search_util/name_search.rb
  - app/models/concerns/client_search.rb
  - drivers/hmis/app/models/hmis/auth_policies/hmis_client_policy.rb
  - drivers/hmis/app/models/hmis/hud/client.rb
---

You need permission to view clients. Without it, **Clients** isn't at the top of the page.

- **Broad Search** has one search box, for a name, a date of birth, an SSN or an ID.
- **Specific Search** has a separate field for each detail, so you can combine them. It also accepts the last four digits of an SSN.

## Broad search

1. Select **Clients** at the top of the page. **Broad Search** is already selected.
2. In the search box, enter one of the details below. You must enter at least three characters.
3. Press Enter.

   ![Clients page with Broad Search selected, and two clients found by the first letters of their names](images/search-for-a-client-1.png)

| Search by | How to enter it |
|---|---|
| Name | The first few letters of the first and last name, such as `ja sm` for Jane Smith. You can also enter just one of the names, or its first three or more letters |
| Date of birth | `mm/dd/yyyy`, including any zeros, such as `03/04/1990` |
| SSN | The full number with dashes, `xxx-yy-zzzz` |
| ID | The client's whole [HMIS ID, Personal ID or Warehouse ID](../glossary/client-ids.md). If the tips below the search box list other IDs, you can use those too |

A name search looks at all the names recorded for a client, not only their primary name. It also finds common nicknames and some similar spellings.

## Specific search

1. Select **Clients** at the top of the page, then **Specific Search**.
2. Fill in one or more fields:
    - **First Name** and **Last Name** find any name recorded for the client that starts with what you enter. They also find primary names that sound like it, and **First Name** finds common nicknames of the primary name.
    - **Personal ID** must be the whole ID. If you fill it in, the other fields are ignored.
    - **SSN** can be the last four digits or the full number. Enter it without dashes.
    - **Date of Birth** must match exactly.
3. Select **Search**. Except with a Personal ID, the results match every field you filled in.

   ![Specific Search with a last name and date of birth filled in, and the one client who matches both](images/search-for-a-client-2.png)

## Check that you have the right client

Select a client in the results to open their profile. To tell similar clients apart first:

- **To see a date of birth,** select **Hidden** next to the client's age. If you don't have permission to view dates of birth, you see only the age.
- **To see more about each client,** select **Cards**. A card can show the client's photo, and up to five enrollments that are open or ended in the last 30 days. You see only what you have permission to view.
- **To shorten a long list,** select **Filter** and choose an organization or project. The list then shows only clients who are or were enrolled there.

## Search from any page

The **Search** box at the top of every page finds both clients and projects. Enter a client's details as you would in a broad search, and results appear as you type. Select a client to open their profile.

![Search box at the top of the page, with two matching clients listed below it](images/search-for-a-client-3.png)

The list shows up to six clients. If there are more, select **See All Results** to open the full list on the **Clients** page.

## If you can't find someone

If nothing matches, the results show **No data**. Try these:

- **Enter less of the name,** or only the first or last name, in case the rest was recorded differently.
- **Fill in fewer fields** in a specific search, because one detail that was recorded differently hides the client.
- **Search by another detail,** such as date of birth. A client is found only by details that are in their record.
- **Check the format of an SSN.** A broad search needs the full number with dashes. To search by the last four digits, use a specific search. It needs any dashes left out.

The client may also have a record that your access doesn't let you find. Your results include only:

- clients who are or were enrolled in a project where you have permission to view clients
- clients who have no enrollments

Someone who can view clients in more projects may find a record that you can't.

A client can be marked as restricted, which limits who can find them and see their identifying details. They are left out of your results unless you have permission to view restricted clients at a project where they are or were enrolled. If a restricted client has no enrollments, nobody can find them by searching.

If the person isn't in Open Path HMIS, [add a new client](add-a-client.md).
