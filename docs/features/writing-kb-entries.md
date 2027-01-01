# Writing KB Entries

A knowledge base (KB) entry is a page of user help for the warehouse, HMIS or both, kept as a file in `kb/`. This guide covers where an entry goes, what it says and how it says it. It's for engineers and AI agents, when writing an entry or reviewing one. [Knowledge Base](warehouse/kb.md) covers the format that the code reads: frontmatter fields, and the syntax for links, callouts and images.

This guide is written in the voice it describes. When you edit it, keep to the rules in [How to write it](#how-to-write-it).

## Who the reader is

Every reader has a task to finish. What differs is the task:

| Reader | Typical tasks | `portals` |
|---|---|---|
| HMIS users: case managers, outreach and shelter workers, intake staff | Collect data about a client: find or add them, complete an intake, record a service, exit them | `hmis` |
| Warehouse users: HMIS Leads, CoC and agency staff | Run a report on a project or CoC, check the data behind it, work from a cohort | `warehouse` |
| Administrators of either app | Add users, configure roles and access, set up forms and services, merge duplicate clients | The app whose pages the entry describes. See below |

HMIS administration is split between the two apps. An entry about the pages under **HMIS Admin** in the
warehouse menu, such as roles and access controls, is for `warehouse`. An entry about the admin pages
inside HMIS, such as forms and services, is for `hmis`.

One person can be more than one of these. Write for the reader doing the task the entry covers. An entry
that helps with tasks in both apps, such as most glossary terms, lists both portals. Most HMIS users don't
use the warehouse, so don't assume that they know it.

A question such as what a field is asking or what a number means comes up during a task. Answer it so that
the reader can carry on: which response to choose, or whether the report counts the clients they expect.

These readers are professionals in homeless services. They know their work, but not the software. They
want to find the right screen, do the task and get back to work. Precise wording helps them more than
simple wording, so an entry uses the field's terms and defines the ones that need it.

Entries are public and serve every installation. Customer names, local policy and real data never belong in one.

## Workflow or concept

Each entry is one type:

| | Workflow | Concept |
|---|---|---|
| Answers | "How do I do this?" | "What is this, and how does it affect me?" |
| Examples | `kb/imports-and-exports/imports/upload-hmis-csv.md` | `kb/glossary/coordinated-entry.md` |
| Summary | The reader's task or situation, in their words, and what the feature does about it | The definition |
| Body opens with | What the reader needs first: permissions, and anything that must already exist | What the definition leaves out |
| Rest of the body | A section per task, in the order the reader meets them: open, create, change, delete. Numbered steps, one action each | Criteria as a list, kinds or parts as a table. If the entry is for one app only, then where the reader meets it there |
| Leaves out | Full definitions. Explain a term in a few words if the step needs it, and link to the concept | Steps. If the entry is for one app only, link to the workflow |
| Source of its claims | The screens and the code behind them | HUD for HUD's terms, the code for ours |

A workflow entry can have a short concept section when the reader can't do the task well without it, such as
which record is kept in a merge. Name it for the reader's question, put it before the steps it explains,
and keep it to what changes how they act or read the screen. If other entries need the same explanation,
make it its own entry. An entry can also be all concept, such as how a report counts clients. An entry like
that has no steps.

An entry about a problem is a workflow. Usually the problem is a section of the entry for the task it
interrupts, such as "If the exit date isn't accepted" in `kb/enrollments/assessments/exit-assessment.md`. Give
it its own entry only when it comes up in several tasks, or has several causes to work through. Name it for what
the reader sees, then give each cause with its fix, and how to tell that it worked.

## Entries shared by both apps

An entry that lists both portals says only what is true for every reader, whichever app they use. An
installation can have the Open Path Warehouse without Open Path HMIS, and many readers use only one of them.

A shared entry doesn't include:

- screens, labels, permissions and steps from either app, and sections such as "Where you see it in Open Path HMIS"
- how a particular report or field in the app calculates the term
- links to entries that are for one app only

HUD's definitions and HUD's own reporting rules can stay, because they don't depend on the app.

Put what you leave out in one of these:

1. **An existing entry for that app**, if one covers the screen or report. This is the first choice.
2. **A new entry for that app**, if the material doesn't belong to one screen or report. Give it the
   [topic](#topics) of the pages it helps with. HMIS and the warehouse can use the same topic, and
   each app suggests only the entries for its own portal.

Either one links to the shared entry for the definition.

To check a shared entry, search it for "in Open Path HMIS", "in the Open Path Warehouse" and bold UI labels.

The exception is a term that is about the apps themselves, such as HMIS or client IDs. Say what each app is
when the entry first mentions it, or link to its glossary entry.

## How much to cover

**A workflow** covers the usual path from start to finish. The task decides the number of steps, so
don't merge or drop steps to be short, or pad to be long. Name what varies with a setting, permission or
custom form, without walking through each variation. Explain a field's responses only where choosing wrongly
is easy, and link to the concept for the rest.

Also cover what commonly stops the reader or goes wrong: a value the app rejects, a button that isn't there, a
mistake to undo. Say what causes it and how to recover. Take these from the validations and permissions in the
code, and from support questions. Unlikely problems and [bugs](#where-each-claim-comes-from) stay out.

**A concept** covers the definition, its criteria and exceptions, and what readers are likely to confuse it
with. A glossary entry is short: if a section answers a different question from "what is this?", it
probably belongs in another entry.

For a HUD data element, also say who it's recorded for, which projects must record it, and when it's left
blank, if HUD says so.

In either type, whatever the entry says about a HUD rule must be complete.

For what the app does, include a condition only if it changes what a reader would expect or do in a case that
comes up in normal use. Leave out conditions that matter only when data was entered wrongly, unless the entry
is about fixing that data.

## Where an entry goes

Entries are filed by subject:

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
2. Setup lives with its feature. CE eligibility rules go in `coordinated-entry/setup`. Only setup that cuts across
   features goes in `administration`.
3. An article about a specific report goes in `reports`, whatever its subject. Files meant for another system go in
   `imports-and-exports`.
4. If an entry still fits two places, pick one and link to it from an entry in the other.
5. Use two folder levels at most. An entry that covers the whole category, or fits none of its subfolders, goes directly
   in the category.
6. Consider a subfolder that isn't listed at about eight related entries.
7. A new top-level folder needs team agreement, which the PR reviewer checks.

A new top-level folder also needs an [`index.md`](warehouse/kb.md#category-index-files). For its `position`, use the
folder's row number in the first table, so `getting-started` is 1 and `glossary` is 10. A subfolder needs an `index.md`
only when the name made from its folder is wrong, such as `hud`, which needs a title to show as "HUD". Overview text goes
in an ordinary entry, not in `index.md`.

## Title and slug

The slug is the entry's address. There are no aliases, so renaming a published entry breaks links to it. Before the
entry is published, check its name against the list below. The
[folder](#where-an-entry-goes) is also part of the slug.

- **The title makes sense by itself.** Search results and the Support menu show titles without their folder or
  summary. "Change a relationship" doesn't say which relationship. "Change a relationship to the head of household"
  does.
- **The title covers what the entry covers.** It is no narrower or broader than the contents.
- **The slug and title agree.** The slug uses the title's main words, so that either one suggests the other. It can
  drop small words.
- **The name comes from the task, term or problem, not the screen.** Menus and button labels change. The exception is an entry
  about one report, which uses the report's name.
- **The words are ones the reader would search for.** If their word isn't the official term, and it's just as
  accurate, use it in the title. Otherwise use it in the summary or body, next to the official term, if it reads
  naturally there. If it doesn't, add it to [`search_terms`](warehouse/kb.md#frontmatter), which readers don't see.
  Search looks for entries that contain every main word typed, in the title, summary, search terms or body. It
  doesn't know synonyms. It does match other forms of a word, such as "exits" and "exiting", so list only one.
- **The name is distinct from other entries.** Read the titles and slugs near it. If both apps have the same task, name
  the app: "Search for a client in Open Path HMIS".
- **The name will last.** Years, versions and words such as "new" appear only when they are what the entry is about.

## Topics

A topic connects an entry to the pages that suggest it in the Support menu. [Knowledge Base](warehouse/kb.md#topics)
covers how that works.

- **A topic names the subject or task a reader needs help with,** such as `duplicate-clients`, not a screen, controller
  or folder.
- **It's narrower than a category.** A `clients` topic would fill the Support menu, which shows every matching entry. Aim
  for five entries or fewer on a topic.
- **Both apps use the same topic names.** Add an app prefix only when the apps really differ, as with
  `hmis-access-controls`.
- **An entry reached only by browsing or links needs no topic.**

## Where each claim comes from

**HUD terms.** If HUD defines the term, HUD's definition is the entry's definition.

1. Look it up every time, even when you're sure, in HUD's current HMIS Data Standards Manual, Data
   Dictionary, Reporting Glossary or program manual. Read the data element's whole section, not only a
   glossary entry, which often leaves out exceptions. For a claim about how HUD reports use the term, also read
   the report's own specification or the Reporting Glossary, because the data element's section can give only
   part of the rule. Don't write from memory.
2. Keep HUD's words for anything that decides who or what counts: "at least 4 separate occasions",
   "place not meant for human habitation", "at least 12 months". Rearranging a sentence is fine. Swapping in a
   simpler word changes the rule.
3. Keep every condition and exception, or say that the list is partial. This applies to the summary too: if
   HUD's definition has two alternatives, don't give only one. If HUD has different rules for different cases,
   such as at project start and at a point in time, give each one or say which one you mean. "Some", "mainly"
   and "depends on" are often used where HUD has an exact rule. Look up the rule and state it.
4. If HUD's documents disagree, leave the point out and raise it in the PR, so that someone can decide.

**Our terms**, such as data source, warehouse client and project group. HUD doesn't define these, so
say what the thing is in our system, from the code.

**What the app does.** Check it in the code, and keep it apart from the definition. "HUD defines X as
…" and "This report counts X by …" are separate statements, because the app can differ from HUD.

**Bugs stay out of entries.** A limit is behavior that is intended or accepted, and the entry can explain it.
A bug is behavior someone would fix, and it belongs in an issue. The entry leaves out the affected detail: the bug,
any workaround, and the intended behavior, which doesn't work. Tell the person responsible for the entry, so that
they can file an issue. If you can't tell whether something is a bug, ask.

**Screens.** A reader who can't find a button the entry names stops trusting the rest.

- Take every label from the source: HAML views and form definitions here, and the `hmis-frontend` repo
  for HMIS screens. If the source doesn't settle it, check the running app. Never guess a label.
- HMIS forms vary by installation. Describe the default form in `drivers/hmis/lib/form_data/default/`, and
  leave out anything only one installation has.
- Installations can rename many labels, through `_('…')` or `Translation.translate('…')`. Use the default text
  in the code, not a value from the dev database.
- Find the permission that guards the action, and the path to the screen from the main menu or another
  page the reader knows.
- If you can't confirm something, leave it out and say so in the PR.

## How to write it

The voice of an entry is calm, exact and plain. The entry states what is true and what to do, and leaves out the rest. Two
entries show this at full length, so read both before you write:

- `kb/imports-and-exports/imports/upload-hmis-csv.md`, a workflow
- `kb/glossary/enrollment.md`, a concept

Use them for the voice and shape. The claims in a new entry need their own sources.

**What a sentence says**

- **The body doesn't repeat the summary,** which readers see just above it.
- **In a concept entry, the definition says what kind of thing the term is,** then what sets it apart.
- **Each sentence makes sense by itself.** "Instead", "it", "this" and "here" need something before them to point to,
  above all in the first sentence.
- **Entries state facts, not advice.** An entry doesn't say what suits a project, what's best, or how a community
  should work. HUD's requirements and its rules for choosing a response are facts: say they are HUD's.
- **Time and amount are specific.** Replace "shortly", "regularly" or "as needed" with the time, number or condition.
  If it varies, say what it depends on. Keep HUD's wording in a HUD rule, even when it's vague.
- **An exception goes with the rule it changes,** in the same sentence, list item or table row. If it differs from what
  the entry says about a similar case, make the difference clear.
- **A short, fixed list of choices is given in full** in a concept entry, or where the reader sets something up. "Such
  as" can leave out the one the reader needs.

**Steps and screens**

- **The condition or place comes before the action,** so that nobody acts before reading it: "If the client is already
  enrolled, select …", "On the **Complete Exit** tab, choose …".
- **A step starts with a verb,** after any condition or place, and uses "select", not "click": "Select **Create
  Client**."
- **UI labels are copied exactly,** in bold.
- **The entry says what happens next** when a step's result isn't obvious, and what a delete leaves behind.
- **The permission matches the task,** in the reader's words, not its code name. If one permission covers more than its
  name says, give both: "You need permission to edit clients, which also lets you add them."
- **The entry describes what the reader sees,** not how it's built. Class, table and GraphQL names stay out.

**Words and layout**

- **One thing has one name,** in this entry and in others, with the full name before the acronym. Don't vary it for
  style.
- **Our apps are always "Open Path HMIS" and "the Open Path Warehouse",** in every entry and at every mention, never
  "HMIS" or "the warehouse" alone. Most readers arrive at a single entry, and their community may have another HMIS or
  warehouse. "An HMIS" or "your HMIS" means any community's system. UI labels and fixed terms, such as "HUD HMIS CSV",
  "Warehouse ID" and "warehouse client", stay as they are.
- **"Installation" is our word, not the reader's.** In an entry for one app, name the app. If a setting changes what the
  reader sees, say who can change it: "An administrator can set the Open Path Warehouse to …".
- **The language is plain and in the present tense,** with "you" for the reader. Short sentences are good until they
  drop a condition. Skip "please" and words such as easily, simply, seamless, powerful and robust.
- **The same content has the same shape.** If one example is a table, so are its siblings.
- **Headings are in sentence case,** named for the task ("Add a case note") or the reader's question ("Who is
  included").
- **A callout is for a short note that must stand out.** Use `[!NOTE]` for something easy to miss, and `[!WARNING]` for
  something that causes harm or is hard to undo.

**Links**

- **A glossary term is linked at its first helpful use in the body,** once per entry, and only when the definition helps
  with that page. Don't link it in a heading or a UI label.
- **A link to a warehouse page comes with the permission it needs,** because not every reader can open every page.
- **An entry for both apps doesn't link to warehouse pages or describe them,** because HMIS users may not have a
  warehouse login. [Entries shared by both apps](#entries-shared-by-both-apps) covers where that material goes.

These examples come from real review comments. The **After** column shows the voice to use:

| Before | Problem | After |
|---|---|---|
| A place that the warehouse gets its data from, such as one HMIS. | Gives an example, but doesn't say what the thing is | The Open Path Warehouse's representation of one system that supplies data, such as an HMIS. Each project, client, and enrollment belongs to a single data source. |
| Homeless here means living in … a place not meant for people to live in | Rewords HUD's criterion | … a place not meant for human habitation |
| It chooses the area's HMIS, and reports to HUD. | Simplified until it's wrong | The CoC designates an HMIS Lead, the organization that operates its HMIS on its behalf. |
| Night-by-night suits large shelters where people come and go. | Advice | *(removed)* |
| A recorded bed night or current living situation counts only if its date is from the entry date through the exit date. One on the exit date counts. *(two paragraphs below the table it qualifies)* | Says the same thing twice, and is far from the rule it changes | A contact on the exit date counts. *(in the street outreach row)* |
| To enroll the person at the same time, start from the project instead. *(first sentence)* | Instead of what? | To add a client and enroll them at the same time, start from the project. |
| **HUD Chronic** is in the enrollment details on the **Enrollment Overview** page. *(in a glossary entry for both apps)* | Only HMIS users have this screen | *(moved to an entry for `hmis`)* |

## Screenshots

A screenshot shows the reader that they're on the right screen, and where to look on it. Whether an entry
needs them depends on what it covers:

| Entry | Screenshots |
|---|---|
| Workflow that crosses several screens, or explains an interface | Expected. One for each screen where the reader has to find something or make a choice |
| Short workflow on one screen | Only if a control or the result is hard to describe |
| Concept | Usually none. Add one if the entry explains something the reader sees in the app, such as a chart |

In a workflow, add one when:

- a step opens a new page, form or dialog that the reader has to work in
- a control is hard to describe or find, such as an unlabeled icon
- the text explains the parts of a screen
- it isn't obvious from the text what the result looks like

Leave one out when:

- the step stays on a screen already shown, and nothing changes that the reader must notice
- the step already says all there is to see, such as a dialog with only a confirm button

Put each one right after the step it supports, cropped to the part that step is about. Someone has to retake
it when that part of the screen changes, so a tight crop also lasts longer.

The text must still work without the image, for readers who can't see it. Name the control and what to do
with it in the step, not only in the picture.

The repo is public, so a screenshot must never show real client data or anything customer-specific.

## Related

- [Knowledge Base](warehouse/kb.md): the format of an entry, and how the apps read and list entries
- [Introduction and Goals](../architecture/01-introduction.md#13-stakeholders): everyone the platform serves, including those who don't read the KB
- [Writing Feature Docs](writing-feature-docs.md): the guide for docs in `docs/features/`, whose readers work in the code
