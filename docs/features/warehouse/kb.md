---
sources:
  - app/assets/stylesheets/application/modules/_kb.scss
  - app/controllers/concerns/kb/page_topics.rb
  - app/controllers/kb/entries_controller.rb
  - app/models/kb/callout.rb
  - app/models/kb/category.rb
  - app/models/kb/content_validator.rb
  - app/models/kb/entry.rb
  - app/models/kb/entry_file.rb
  - app/models/kb/entry_link.rb
  - app/models/kb/entry_prose.rb
  - app/models/kb/entry_search.rb
  - app/models/kb/glossary_report.rb
  - app/models/kb/installation_features.rb
  - app/models/kb/library.rb
  - app/models/kb/visibility.rb
  - app/models/menu/menu.rb
  - app/renderers/kb/entry_markdown.rb
  - app/renderers/safe_user_markdown.rb
  - drivers/hmis/app/graphql/types/hmis_schema/has_kb_entries.rb
  - drivers/hmis/app/graphql/types/hmis_schema/kb_category.rb
  - drivers/hmis/app/graphql/types/hmis_schema/kb_entry.rb
  - lib/tasks/kb.rake
---

# Knowledge Base

Knowledge base (KB) entries are user help, written as markdown files in `kb/` and read through `Kb::Library`. The warehouse shows them at `/kb`, and the HMIS GraphQL API serves them to `hmis-frontend`. This doc covers how to write an entry and where to file it, the help pages, the HMIS API, how a page links to its help, how entries are looked up and searched, and what CI checks. The HMIS screens live in the `hmis-frontend` repo and aren't covered here.

Entries live in the repo so that help changes in the same PR as the code it describes. [ADR 0010](../../adr/0010-in-app-knowledge-base.md) records that decision, which is still proposed.

The repo is public. Entries must not contain confidential or customer-specific information.

## Writing an entry

Copy this into a file such as `kb/enrollments/enrollment-exit.md`:

```markdown
---
title: Exiting a client
summary: An exit records when a client left a project and where they went.
portals:
  - hmis
requires_features:
  - hmis
topics:
  - exits
sources:
  - drivers/hmis/app/graphql/mutations/submit_assessment.rb
  - drivers/hmis/app/graphql/mutations/submit_household_assessments.rb
---

To exit a client, submit an exit assessment for their enrollment.

## Before you start

- Finish the client's intake assessment. An incomplete enrollment can't be exited.
- For a household, check who is leaving:
    - The head of household can't exit before the other members.
    - If other members are staying, choose a new head of household first.

## Exit the client

1. In the client's enrollment, go to **Household** and select **Exit Assessment**, or **Household Exits** if there are several members.
2. Fill in the assessment, including the exit date and destination.
3. Submit it. For a household, select the members who are leaving and submit their assessments together.

If the client has more than one record, see [Duplicate clients](../clients/duplicate-clients.md).
```

### File names, slugs and categories

An entry's slug is its path inside `kb/` without `.md`. The example's slug is `enrollments/enrollment-exit`.

- Every entry sits in a folder. Folders are categories and can be nested. [Where an entry goes](#where-an-entry-goes) says which to use.
- File and folder names use only lowercase letters, numbers and hyphens.
- An entry can't share its path with a category: `a/b.md` is rejected when the folder `a/b/` contains any `.md` file. Name an overview of that folder something like `a/b/about-b.md`.
- An entry can't be named `index`. An `index.md` [describes its folder](#describing-a-category) instead.

### Where an entry goes

Entries are filed by subject. The app, the installation's features and the pages that suggest an entry are recorded in its frontmatter instead, because one subject often spans both apps and menus get rearranged.

| Folder | Holds | Subfolders |
|---|---|---|
| `getting-started` | Signing in, two-factor, your account, finding your way around, downloads | |
| `clients` | Search, records, photos, files, alerts, duplicates and merging, consent, restricted records, chronic status | `privacy-and-consent` |
| `enrollments` | Intake to exit, current living situations, case notes, bed nights | `households`, `assessments`, `services` |
| `coordinated-entry` | Referrals, eligibility, available units, CE assessments and events in HMIS | `referrals`, `setup` |
| `cohorts` | Using, building and maintaining cohorts | |
| `projects` | Organizations, projects, funders, inventory, units, participation, project groups | |
| `imports-and-exports` | Data sources, CSV uploads, overrides, HMIS CSV exports, APIs | `imports`, `exports` |
| `reports` | Running and reading reports | See below |
| `administration` | Setup that cuts across features | `access`, `forms`, `site-settings`, `monitoring` |
| `glossary` | One short entry per term, such as chronic homelessness or head of household | |

| Subfolder of `reports` | Holds |
|---|---|
| `using-reports` | Filters, favorites, sharing |
| `hud` | APR, CAPER, SPM, LSA, PIT, HIC and the other HUD reports |
| `performance` | Performance reports, population dashboards and Nightly Census |
| `data-quality` | Data quality reports |
| `client-lists-and-demographics` | Client lists and demographic reports, including most of the report catalog's "Operational" group |
| `program-reports` | Rapid rehousing, permanent supportive housing, shelter, youth |
| `audit` | User access and activity |
| `public` | Public reports and publishing them |

A folder is created with its first entry, so not all of these exist. The `index.md` files in `kb/` show which top-level folders do.

1. File an entry by what the reader is working on, not by the screen or app.
2. Setup lives with its feature. CE eligibility rules go in `coordinated-entry/setup`. Only setup that cuts across features goes in `administration`.
3. An article about a specific report goes in `reports`, whatever its subject. Files meant for another system go in `imports-and-exports`.
4. If an entry still fits two places, pick one and link to it from an entry in the other.
5. Use two folder levels at most. Use the subfolders above from their first entry, even when that leaves a folder with one entry. An entry that covers the whole category, or fits none of its subfolders, goes directly in the category.
6. Consider a subfolder that isn't listed at about eight related entries. Entries already published stay where they are.
7. A new top-level folder needs an `index.md` and team agreement. CI checks only for the file, so the PR reviewer checks the agreement.

Choose the folder with care, because it is part of the slug. Moving a published entry breaks links to it, and there are no aliases to keep an old slug working.

### Describing a category

An `index.md` gives its folder a title and summary for the help pages. For example, `kb/imports-and-exports/index.md`:

```markdown
---
title: Imports and exports
summary: Getting data into and out of the warehouse, including data sources, CSV uploads and HMIS CSV exports.
position: 7
---
```

| Field | Top-level folder | Subfolder |
|---|---|---|
| `title` | Required | Required |
| `summary` | Required | Required |
| `position` | Required, a positive whole number that no other folder uses | Not allowed |

It can't have other fields or a body. Overview text goes in an ordinary entry, which search and topics can find.

- Every top-level folder needs one. This also catches a misspelled folder name, which would otherwise create a new category.
- `position` sets the order of categories on `/kb`. Use the folder's row number in the table of folders above, so `getting-started` is 1 and `glossary` is 10. Gaps are fine.
- A subfolder needs one only when the name made from its folder is wrong. `data-quality` becomes "Data quality" by itself, but `hud` needs a title to show as "HUD". Subfolders sort by name.
- Readers see the title and summary, so describe what the category contains and leave out filing instructions.
- It isn't an entry, so it doesn't appear in search or suggestions, and entries can't link to it.

### Frontmatter

| Field | Required | Purpose |
|---|---|---|
| `title` | Yes | Heading shown on the page, in lists and in popovers |
| `summary` | Yes | Plain-text answer to "what is this?", shown under the title, in lists and in popovers. Don't repeat it at the start of the body |
| `portals` | Yes | The apps the entry is for: `warehouse`, `hmis`, or both. See [Portals](#portals) |
| `requires_features` | No | Features the installation must have turned on, all of them: `hmis`, `hmis_ce`, `access_controls` (any active user uses access controls), `cas` |
| `topics` | No | Help topics the entry covers. See [Topics](#topics) |
| `sources` | No | Warehouse code files the entry describes, as paths from the repo root |

`portals`, `requires_features`, `topics` and `sources` are lists. Leave an optional field out instead of giving it an empty list. List each field once, because a repeated field fails validation. Quote any value that contains a colon and a space, or a space and a `#`. Without quotes, YAML treats everything from that `#` on as a comment and drops it, and validation doesn't catch that.

A PR that changes a file in `sources` gets a comment naming the entry, from the same check that covers `sources` in `docs/`. [Writing Feature Docs](../writing-feature-docs.md#sources-frontmatter) explains which files to list.

### Portals

`portals` says which app's readers an entry is for, and `requires_features` says what the installation has turned on. An installation can run both apps, and most HMIS users don't use the warehouse, so a warehouse article isn't relevant to them even when its features are on.

- An article about the HMIS admin pages is for `warehouse`, because the warehouse serves those pages.
- Only an entry for `warehouse` alone can link to warehouse pages. For an entry in both, give menu directions or write two entries.

Each app lists only the entries that are for it. See [What each app lists](#what-each-app-lists).

### Topics

A slug identifies an entry, and a topic identifies what a page is about. Pages find entries by topic, so moving an entry doesn't change which pages find it.

- A topic names the subject or task a user needs help with, such as `duplicate-clients`, not a screen, controller or folder.
- A category name is too broad for a topic. A `clients` topic would fill the Support menu, which shows every matching entry.
- Aim for five entries or fewer on a topic.
- Topic names use only lowercase letters, numbers and hyphens. They can't contain slashes.
- The Warehouse and HMIS share one set of topic names. Add an app prefix only when the apps really differ, as with `hmis-access-controls`.
- An entry declares every topic it covers. Its slug doesn't count as one. An entry reached only by browsing or links needs no topic.
- Several entries can cover one topic, and a page can name several topics. Each app lists only its own entries, and only those whose features the installation has, so one topic can lead to different entries in different places.

### Markdown

`Kb::EntryMarkdown` renders entries with the same markdown extensions as `SafeUserMarkdown`, and also escapes raw HTML.

- A top-level list needs a blank line before it. Without one it renders as plain text.
- A nested list is indented four spaces, with no blank line before it. A blank line adds extra spacing.
- Code fences, links to headings and raw HTML don't work.
- Images aren't supported.

#### Callouts

A callout sets a short note apart from the text. It uses [GitHub's syntax](https://docs.github.com/en/get-started/writing-on-github/getting-started-with-writing-and-formatting-on-github/basic-writing-and-formatting-syntax#alerts), so it also shows as a callout when browsing the repo:

```markdown
> [!WARNING]
> Data imported into the wrong data source is hard to remove.
```

- Use `[!NOTE]` for something easy to miss, and `[!WARNING]` for something that causes harm or is hard to undo. GitHub's other types fail validation.
- The marker goes on a line of its own, in capitals, with the text on the next line.
- A quote without a marker is an ordinary quote.

### Links

| Link | Goes to |
|---|---|
| `../clients/duplicate-clients.md` | Another entry, by its file path relative to this one |
| `/admin/roles` | A warehouse page. Only in entries for `warehouse` alone |
| `https://…`, `http://…`, `ftp://…`, `mailto:…` | An external address, which isn't checked |

Relative paths also work when browsing the repo on GitHub. `Kb::EntryLink.resolve` turns one into the other entry's slug, for both the validator and the renderer. The renderer links to `/kb/<slug>` for both apps, so `hmis-frontend` has to serve entries at that path.

A link to a warehouse page must be a plain path to a page that exists, with no record ID, query or `#`. A path that only redirects doesn't count, and pages under `/hmis_admin` exist only where HMIS is enabled. Not every reader can open every page, so say what permission is needed.

HMIS users may not have a warehouse login, so `Kb::EntryMarkdown` never links to a warehouse page for HMIS, even in an entry that is only for `warehouse`. It shows the link's text instead, so `[Roles](/admin/roles)` reads as "Roles".

Any other link fails validation, including `/kb`, `/kb/<slug>` and a path that leaves `kb/`. The renderer shows such a link as text. Redcarpet doesn't apply `safe_links_only` to links a custom renderer handles, so `Kb::EntryMarkdown` itself is what blocks targets such as `javascript:`.

#### Glossary links

Link a glossary term at its first helpful use in the body text, once per entry, and only when the definition helps with that page. Don't link it in a heading, a UI label or a routine use of "HMIS", which usually means Open Path HMIS.

`rails kb:glossary_report` suggests where links or definitions may be missing. It lists:

- glossary terms that an entry uses without linking to them, with the file and line of the first use
- acronyms that aren't in the title of a glossary entry
- glossary entries that nothing outside the glossary links to

It looks for the wording of glossary titles, so it misses variants such as "chronically homeless". It ignores headings, bold text, code and text that is already a link. The report is advisory: many of its suggestions need no change, and CI doesn't check them.

## Help pages

| Page | Shows |
|---|---|
| `/kb` | Each category's title, linked to its page, and summary, and a search box. A search lists the matching entries instead, best match first |
| `/kb/<category>` | A top-level folder's title and summary, its own listed entries, then a section for each subfolder with its entries. A subfolder has no page of its own and returns 404 |
| `/kb/<slug>` | One entry, listed or not. If its `requires_features` are not met, a note says the feature isn't available. An unknown slug returns 404 |

"Listed" means that [the warehouse lists the entry](#what-each-app-lists). An entry that is only for `hmis` still opens by its link, with no note. A category or subfolder with no listed entry is left out, and the category's page returns 404.

The pages are open to any logged-in user, whatever their permissions, and work whether or not the [Support menu flag](#turning-on-the-support-menu-links) is on.

## HMIS API

`Types::HmisSchema::HasKbEntries` adds the KB queries to the [HMIS GraphQL API](../hmis/hmis-graphql.md). They follow the same rules as the help pages, with HMIS as the reader's app:

| Query | Returns |
|---|---|
| `kbTopic` | Listed entries for a list of topics, in topic order. Unknown topics match nothing |
| `kbCategories` | Top-level categories, in display order |
| `kbCategory` | One top-level category by folder path. Null for a subfolder, an unknown path, or a category with no listed entry |
| `kbSearch` | Listed entries that match the text, best match first. Blank text matches nothing |
| `kbEntry` | One entry by slug, listed or not. Null if unknown |

- Any signed-in HMIS user can read any entry, whatever their permissions. Before an HMIS goes live, the API's go-live check still limits it to that HMIS's administrators.
- `kbEntry` opens an entry whose `requires_features` are not met, with `available` false. The client has to show the note that the feature isn't available.
- Topics are strings and not an enum, so a new topic doesn't change the schema. A misspelled topic returns an empty list and no error.
- `bodyHtml` is the same markup the warehouse uses, including the `table` and `kb-callout` CSS classes. The warehouse's styles for them don't come with it, so the client has to supply its own.

## Linking a page to its help

A page names topics, not entry slugs, and the Support menu suggests the entries that cover them. This section covers warehouse pages. For HMIS, `kbTopic` in the [HMIS API](#hmis-api) looks up entries by topic.

A controller names its pages' topics with `add_kb_page_topics`, usually in a `before_action`:

```ruby
class UploadsController < ApplicationController
  before_action -> { add_kb_page_topics('hmis-csv-upload') }
```

With the flag on, the Support menu links to each listed entry that covers one of the topics. Use `only:` or `except:` to limit the topics to some actions, or call the method inside an action when they depend on the data. It's available to every controller that inherits from `ApplicationController`.

Topics are ordered, most specific first, and suggestions follow that order. Entries on the same topic are sorted by slug, and an entry that covers several of the topics appears once, at the first.

Each call puts its topics ahead of those already added. A parent class's `before_action`s run first, so a subclass's topics come before its parent's. A call can't remove topics added earlier.

## Turning on the Support menu links

The `AppConfigProperty` key `kb/help_link_enabled` switches an installation's Support menu to the KB. Only the JSON boolean `true` turns it on. To turn it off, delete the row, because `AppConfigProperty` can't save `false`.

| Flag | Support menu |
|---|---|
| Off (default) | Built from `helps` records (`GrdaWarehouse::Help`): a Help link where the page has a record, and Help Documents and Edit Help or Add Help Here for users with `can_edit_help` |
| On | A Knowledge Base link to `/kb` on every page, and a Suggested group with a link to each listed entry that covers the page's topics. The group is left out when there are none. Links open in a new tab. `helps` records are ignored |

Finding suggestions parses all of `kb/` each time the menu renders, so `Menu::Menu` skips it on a page with no topics.

Before turning the flag on for an installation, check each page with a stock `helps` link, listed in `GrdaWarehouse::Help.active_defaults`. Each needs either a topic with an entry, or a decision that it doesn't need one. Otherwise the page loses its link to specific help, and its menu offers only `/kb`.

## Looking up entries

The help pages, search, suggestions and the HMIS API read entries only through `Kb::Library`. Going through one layer leaves room to override entries by slug for one installation without changing the callers. `Kb::ContentValidator` and `Kb::GlossaryReport` also read the files directly, because they report on the files themselves.

It is created for the app the reader is in, as in `Kb::Library.new(portal: Kb::Entry::WAREHOUSE_PORTAL)`. `portal` is required, so leaving it out raises an error instead of listing the wrong entries.

| Call | Entries it covers |
|---|---|
| `Kb::Library#listed` | Those the app lists |
| `Kb::Library#categories` | Those the app lists, as a tree of `Kb::Category` |
| `Kb::Library#find_category` | Those the app lists, in one top-level category |
| `Kb::Library#for_topic` | Those the app lists |
| `Kb::Library#for_topics` | Those the app lists |
| `Kb::Library#search` | Those the app lists |
| `Kb::Library#find_by_slug` | Every entry |
| `Kb::Library#all` | Every entry |
| `Kb::Library#slugs` | Every entry |

Opening an entry by its link, and links between entries, use the calls that cover every entry.

`Kb::Library#categories` builds its tree from the listed entries and takes titles, summaries and positions from the `index.md` files, so a folder with nothing to list is left out even if it has an `index.md`. `#find_category` picks from that tree. No call returns an `index.md` as an entry.

### What each app lists

`Kb::Visibility` decides whether an app lists an entry when browsing, searching, looking up topics and suggesting help. `Kb::Library` applies it, so a change to the rules is made in that one class. An entry is listed when both are true:

- Its `portals` include the app the reader is in. `Kb::Visibility::LISTED_PORTALS` holds this rule. The warehouse leaves out entries that are only for `hmis`, and HMIS leaves out entries that are only for `warehouse`.
- Its `requires_features` are all met.

These are relevance rules, not access control.

A `Kb::Library` parses the files once and keeps them for its lifetime, so a long-lived instance misses file changes. Availability is worked out on every call instead, because the `hmis_ce` setting can change while the app runs. `Kb::InstallationFeatures` maps each name in `requires_features` to the app's check for that feature. The HMIS API creates one library per GraphQL query and shares it between fields.

### Search

`Kb::Library#search` returns the entries that match what a user typed, best match first. `Kb::EntrySearch` does the work with Postgres full-text search:

- An entry has to contain every word, in its title, summary or body. Other forms of a word match, and common words such as "how" are ignored.
- A match in the title ranks highest, then the summary, then the body.
- When nothing matches, it looks for titles with similar spelling, to allow for typos.

There is no search index. Each search sends the entries' text to Postgres, so the files stay the only copy and a deploy has nothing to sync.

## What CI checks

`spec/models/kb/content_spec.rb` runs `Kb::ContentValidator` on `kb/` and lists each problem with its file. It checks the rules above for names, frontmatter, links, images, callouts and `index.md` files, and that each entry has a body. It doesn't catch code fences, raw HTML, list spacing or reference links with no definition.

`spec/controllers/concerns/kb/page_topics_spec.rb` fails when a page names a topic that no entry for `warehouse` covers, ignoring `requires_features`. An entry that is only for `hmis` doesn't count, because the warehouse serves all of these pages and wouldn't list it. It searches the source for literal strings in `add_kb_page_topics` calls in controllers, so a topic worked out at runtime needs its own request spec. It doesn't check topics that `hmis-frontend` names.

A link to an entry is valid even if the app doesn't list that entry. Both the validator and the lookup work when `kb/` doesn't exist.

`Kb::Library` raises `Kb::EntryFile::ParseError` if a file's frontmatter can't be parsed. One malformed entry breaks every lookup, which with the flag on includes every page with topics. A malformed `index.md` breaks only `Kb::Library#categories` and `#find_category`. The spec keeps such files from being merged.

## Related

- [HMIS GraphQL](../hmis/hmis-graphql.md): the API that serves entries to HMIS, and its checked-in schema
- [ADR 0010](../../adr/0010-in-app-knowledge-base.md): why help lives in the repo, and the alternatives considered
- [App Config Property](app-config-property.md): the key-value store that holds the Support menu flag
- [Writing Feature Docs](../writing-feature-docs.md): the `sources` rules shared with `docs/`
