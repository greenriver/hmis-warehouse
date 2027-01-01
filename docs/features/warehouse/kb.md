---
sources:
  - app/controllers/concerns/kb/page_topics.rb
  - app/controllers/kb/entries_controller.rb
  - app/models/kb/callout.rb
  - app/models/kb/content_validator.rb
  - app/models/kb/entry_image.rb
  - app/models/kb/entry_link.rb
  - app/models/kb/entry_search.rb
  - app/models/kb/installation_features.rb
  - app/models/kb/library.rb
  - app/models/kb/visibility.rb
  - app/models/menu/menu.rb
  - app/renderers/kb/entry_markdown.rb
  - drivers/hmis/app/controllers/hmis/kb_images_controller.rb
  - drivers/hmis/app/graphql/types/hmis_schema/has_kb_entries.rb
  - drivers/hmis/app/graphql/types/hmis_schema/kb_entry.rb
---

# Knowledge Base

Knowledge base (KB) entries are user help, written as markdown files in `kb/` and read through `Kb::Library`. The warehouse shows them at `/kb`, and the HMIS GraphQL API serves them to `hmis-frontend`. The HMIS screens live in that repo and aren't covered here.

Entries live in the repo so that help changes in the same PR as the code it describes. [ADR 0010](../../adr/0010-in-app-knowledge-base.md) records that decision.

The repo is public. Entries must not contain confidential or customer-specific information.

## Writing an entry

This section covers the format. [Writing KB Entries](../writing-kb-entries.md) covers what an entry says: its reader, type, sources and voice.

Start from an existing entry, such as `kb/enrollments/assessments/exit-assessment.md`. An entry's slug is its path inside `kb/` without `.md`, so that one is `enrollments/assessments/exit-assessment`. Folders are categories.

`spec/models/kb/content_spec.rb` runs `Kb::ContentValidator` on every file in `kb/` and lists each problem with its file.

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

A folder is created with its first entry, so not all of these exist.

1. File an entry by what the reader is working on, not by the screen or app.
2. Setup lives with its feature. CE eligibility rules go in `coordinated-entry/setup`. Only setup that cuts across features goes in `administration`.
3. An article about a specific report goes in `reports`, whatever its subject. Files meant for another system go in `imports-and-exports`.
4. If an entry still fits two places, pick one and link to it from an entry in the other.
5. Use two folder levels at most. An entry that covers the whole category, or fits none of its subfolders, goes directly in the category.
6. Consider a subfolder that isn't listed at about eight related entries.
7. A new top-level folder needs team agreement, which the PR reviewer checks.

Choose the folder with care, because it is part of the slug. Moving a published entry breaks links to it, and there are no aliases to keep an old slug working.

### Describing a category

An `index.md` gives its folder a title and summary for the help pages, as in `kb/imports-and-exports/index.md`. It isn't an entry, so overview text goes in an ordinary entry, which search and topics can find.

- Every top-level folder needs one. Its `position` sets the order of categories on `/kb`. Use the folder's row number in the table above, so `getting-started` is 1 and `glossary` is 10. Gaps are fine.
- A subfolder needs one only when the name made from its folder is wrong. `data-quality` becomes "Data quality" by itself, but `hud` needs a title to show as "HUD".

### Frontmatter

| Field | Required | Purpose |
|---|---|---|
| `title` | Yes | Heading shown on the page, in lists and in popovers |
| `summary` | Yes | Plain text shown under the title, in lists and in popovers. Don't repeat it at the start of the body. [Writing KB Entries](../writing-kb-entries.md#workflow-or-concept) covers what it says |
| `portals` | Yes | The apps whose readers the entry is for: `warehouse`, `hmis`, or both |
| `requires_features` | No | Features the installation must have turned on, all of them, by their names in `Kb::InstallationFeatures::CHECKS`. `access_controls` is on when any active user uses access controls |
| `topics` | No | Help topics the entry covers. See [Topics](#topics) |
| `search_terms` | No | Words readers search for that don't fit in the entry's text, such as `discharge` for an entry about exits. Search ranks them like the summary. Readers don't see them |
| `sources` | No | Warehouse code files the entry describes, as paths from the repo root |

Quote any value that contains a colon and a space, or a space and a `#`. YAML reads an unquoted `#` after a space as the start of a comment.

`portals` is separate from `requires_features` because an installation can run both apps, and most HMIS users don't use the warehouse. A warehouse article isn't relevant to them even when its features are on. [Writing KB Entries](../writing-kb-entries.md#who-the-reader-is) covers which to choose, including for the HMIS admin pages.

A PR that changes a file in `sources` gets a comment naming the entry, from the same check that covers `sources` in `docs/`. [Writing Feature Docs](../writing-feature-docs.md#sources-frontmatter) explains which files to list.

### Topics

A slug identifies an entry, and a topic identifies what a page is about. Pages find entries by topic, so moving an entry doesn't change which pages find it.

- A topic names the subject or task a user needs help with, such as `duplicate-clients`, not a screen, controller or folder.
- A category name is too broad for a topic. A `clients` topic would fill the Support menu, which shows every matching entry.
- Aim for five entries or fewer on a topic.
- The warehouse and HMIS share one set of topic names. Add an app prefix only when the apps really differ, as with `hmis-access-controls`.
- An entry reached only by browsing or links needs no topic.

### Markdown

- A top-level list needs a blank line before it.
- A nested list is indented four spaces, with no blank line before it.
- Code fences and raw HTML aren't supported.

A callout sets a short note apart from the text. It uses [GitHub's syntax](https://docs.github.com/en/get-started/writing-on-github/getting-started-with-writing-and-formatting-on-github/basic-writing-and-formatting-syntax#alerts), so it also shows as a callout when browsing the repo:

```markdown
> [!WARNING]
> Data imported into the wrong data source is hard to remove.
```

Use `[!NOTE]` for something easy to miss, and `[!WARNING]` for something that causes harm or is hard to undo. GitHub's other types aren't supported.

### Links

| Link | Goes to |
|---|---|
| `../clients/duplicate-clients.md` | Another entry, by its file path relative to this one |
| `/admin/roles` | A warehouse page, by a plain path with no record ID, query or `#`. Only in entries for `warehouse` alone |
| `https://…`, `http://…`, `mailto:…` | An external address, which isn't checked |

Not every reader can open every warehouse page, so say what permission is needed. HMIS users may not have a warehouse login, so an entry for both apps doesn't link to warehouse pages or describe them. [Writing KB Entries](../writing-kb-entries.md#entries-shared-by-both-apps) covers where that material goes.

#### Glossary links

Link a glossary term at its first helpful use in the body text, once per entry, and only when the definition helps with that page. Don't link it in a heading, a UI label or a routine use of "HMIS", which usually means Open Path HMIS.

### Images

An image is a file in `kb/`, in the same PR as the entry that shows it. The entry refers to it by a path relative to its own file, so it also shows when browsing the repo:

```markdown
![The exit form with the destination field open](images/exit-form.png)
```

- Name the file and its folders with only lowercase letters, numbers and hyphens, as for entries. Rename a screenshot such as `Screenshot (1).png`, because spaces and parentheses can break the image's path or put part of it in search.
- `Kb::EntryImage::CONTENT_TYPES` lists the supported types. Extensions must be lowercase. SVG is left out because it can contain scripts, which run when the file is opened directly.
- The text in brackets is required. It describes the image for readers who can't see it. Search finds it, but not the file's path.
- The repo is public, so a screenshot must never show real client data or anything customer-specific.

Any logged-in user can open an image, as with entries. Each app serves images from its own URL, because HMIS users may not have a warehouse login. The warehouse uses the image's path under `/kb`. HMIS uses `/hmis/kb_images/`, because `hmis-frontend` serves `/kb` itself and proxies only `/hmis/*` to the backend. `Kb::EntryMarkdown` writes the URL for the app the reader is in.

## Which entries each app lists

`Kb::Visibility` decides whether an app lists an entry when browsing, searching, looking up topics and suggesting help. An entry is listed when both are true:

- Its `portals` include the app the reader is in.
- Its `requires_features` are all met. `Kb::InstallationFeatures` maps each name to the app's check for that feature.

These are relevance rules, not access control. Any logged-in user of either app can open any entry by its link, whatever their permissions. HMIS access as a whole is still subject to the [go-live gate](../hmis/multi-hmis-support.md#go-live-gate). When its features are off, the warehouse page says that the feature isn't available.

## How entries are read

The help pages, the Support menu and the HMIS API look up entries only through `Kb::Library`. Going through one layer leaves room to override entries by slug for one installation without changing the callers.

Files are parsed once per process, because `kb/` only changes on deploy. Development reads them again on each request, so edits show without a restart. Whether an entry is listed is still checked on every call.

`Kb::EntrySearch` searches with Postgres full-text search and has no index. Each search sends the entries' text to Postgres, so the files stay the only copy and a deploy has nothing to sync.

## HMIS API

`Types::HmisSchema::HasKbEntries` adds the KB queries to the [HMIS GraphQL API](../hmis/hmis-graphql.md). `hmis-frontend` is responsible for:

- **Serving entries at `/kb/<slug>`.** Links between entries use that path in both apps.
- **Showing that a feature isn't available.** `kbEntry` returns an entry whose `requires_features` are not met, with `available` false.
- **Styling `bodyHtml`.** It is the same markup the warehouse uses, including the `table` and `kb-callout` CSS classes, without the warehouse's styles. Images have no size set, so a wide screenshot overflows the page unless the frontend limits its width.
- **Identifying the HMIS in development.** The browser requests images itself, without the headers that the frontend's code adds to its own requests. The dev proxy has to add `X-Hmis-Dev-Host`, or [the request fails](../hmis/multi-hmis-support.md).
- **Naming topics that exist.** Topics are strings and not an enum, so a new topic doesn't change the schema. An unknown topic returns an empty list and no error.

## Linking a page to its help

A page names topics, not entry slugs, and the Support menu suggests the listed entries that cover them. In HMIS, `kbTopic` does the lookup.

A warehouse controller names its pages' topics with `add_kb_page_topics`, most specific first:

```ruby
class UploadsController < ApplicationController
  before_action -> { add_kb_page_topics('hmis-csv-upload') }
end
```

`spec/controllers/concerns/kb/page_topics_spec.rb` fails when a controller names a topic that no entry for `warehouse` covers. It reads string literals from the source, so a topic worked out at runtime needs its own request spec.

## Replacing the old Warehouse help

The Support menu shows either the old help or the KB, never both. The `AppConfigProperty` key `kb/help_link_enabled` decides which:

- **Off (the default):** the menu links to `helps` records (`GrdaWarehouse::Help`) and doesn't mention the KB.
- **On (the JSON boolean `true`):** the menu has a Knowledge Base link on every page and a Suggested group for the page's topics. It ignores `helps` records.

The flag controls only the Support menu. Either way, the `/kb` pages open by direct link, and the "Getting Started" links in the warehouse and HMIS admin "Access" menus open KB entries.

Before turning the flag on for an installation, check each page with a stock `helps` link, listed in `GrdaWarehouse::Help.active_defaults`. Each needs either a topic with an entry, or a decision that it doesn't need one. Otherwise the page loses its link to specific help, and its menu offers only `/kb`.

## Related

- [HMIS GraphQL](../hmis/hmis-graphql.md): the API that serves entries to HMIS, and its checked-in schema
- [ADR 0010](../../adr/0010-in-app-knowledge-base.md): why help lives in the repo, and the alternatives considered
- [App Config Property](app-config-property.md): the key-value store that holds the Support menu flag
- [Writing KB Entries](../writing-kb-entries.md): what an entry says and how
- [Writing Feature Docs](../writing-feature-docs.md): the `sources` rules shared with `docs/`
