# Writing KB Entries

What a knowledge base (KB) entry in `kb/` says and how it says it. It applies to engineers and to AI agents, when writing an entry or reviewing one. [Knowledge Base](warehouse/kb.md) covers the format: folders, frontmatter, links, callouts and images.

KB entries cover the warehouse and HMIS.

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
want to find the right screen, do the task and get back to work. Being precise helps them more than
being simple: use the field's terms, and define the ones that need it.

Entries are public and serve every installation. Leave out customer names, local policy and real data.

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
| Truth comes from | The screens and the code behind them | HUD for HUD's terms, the code for ours |

A workflow entry can have a short concept section when the reader can't do the task well without it, such as
which record is kept in a merge. Name it for the reader's question, put it before the steps it explains,
and keep it to what changes how they act or read the screen. If other entries need the same explanation,
make it its own entry. An entry can also be all concept, such as how a report counts clients. Don't
invent steps for it.

An entry about a problem is a workflow. Usually the problem is a section of the entry for the task it
interrupts, such as "If the exit date isn't accepted" in `kb/enrollments/assessments/exit-assessment.md`. Give
it its own entry only when it comes up in several tasks, or has several causes to work through. Name it for what
the reader sees, then give each cause with its fix, and how to tell that it worked.

## Entries shared by both apps

An entry that lists both portals says only what is true for every reader, whichever app they use. An
installation can have the warehouse without Open Path HMIS, and an HMIS user may not know that there is a
warehouse, or which one an entry means. "In HMIS" and "in the warehouse" are clear only in an entry written
for that app's users.

Leave out of a shared entry:

- screens, labels, permissions and steps from either app, and sections such as "Where you see it in HMIS"
- how a particular report or field in the app calculates the term
- links to entries that are for one app only

HUD's definitions and HUD's own reporting rules can stay, because they don't depend on the app.

Put what you leave out in one of these:

1. **An existing entry for that app**, if one covers the screen or report. This is the first choice.
2. **A new entry for that app**, if the material doesn't belong to one screen or report. Give it the
   [topic](warehouse/kb.md#topics) of the pages it helps with. HMIS and the warehouse can use the same topic, and
   each app suggests only the entries for its own portal.

Either one links to the shared entry for the definition.

To check a shared entry, search it for "in HMIS", "in the warehouse" and bold UI labels.

The exception is a term that is about the apps themselves, such as HMIS or client IDs. Say what each app is
when the entry first mentions it.

## How much to cover

**A workflow** covers the usual path from start to finish. The task decides the number of steps, so don't
merge or drop steps to be short, or pad to be long. Name what varies with a setting, permission or custom
form, without walking through each variation. Explain a field's responses only where choosing wrongly is
easy, and link to the concept for the rest.

Also cover what commonly stops the reader or goes wrong: a value the app rejects, a button that isn't there, a
mistake to undo. Say what causes it and how to recover. Take these from the validations and permissions in the
code, and from support questions. Leave out unlikely ones, and [bugs](#where-each-claim-comes-from).

**A concept** covers the definition, its criteria and exceptions, and what readers are likely to confuse it
with. A glossary entry is short: if a section answers a different question from "what is this?", it
probably belongs in another entry.

What you do say about a HUD rule must be complete in either type.

## Title and slug

The slug is the entry's address, and there are no aliases, so renaming a published entry breaks links to it.
Choose the name with care before the entry is published. "Where an entry goes" in [Knowledge Base](warehouse/kb.md#where-an-entry-goes)
covers the folder, which is also part of the slug.

- **Specific enough to stand alone.** Titles show in search results and the Support menu without their folder
  or summary. "Change a relationship" doesn't say which relationship. "Change a relationship to the head of
  household" does.
- **Covers what the entry covers.** Not narrower or broader than its contents.
- **Slug and title agree.** Use the title's main words in the slug, so that either one suggests the other. The
  slug can drop small words.
- **Named for the task, term or problem, not the screen.** Menus and button labels change. The exception is an entry
  about one report, which uses the report's name.
- **In words the reader would search for.** If their word isn't the official term, and it's just as accurate, use
  it in the title. Otherwise use it in the summary or body, next to the official term, if it reads naturally
  there. If it doesn't, add it to [`search_terms`](warehouse/kb.md#frontmatter), which readers don't see. Search
  doesn't know synonyms. It looks for entries that contain every main word typed, in the title, summary, search
  terms or body. It does match other forms of a word, such as "exits" and "exiting", so list only one.
- **Distinct from other entries.** Read the titles and slugs near it. If both apps have the same task, name the
  app: "Search for a client in HMIS".
- **Likely to last.** Leave out years, versions and words such as "new", unless they are what the entry is about.

## Where each claim comes from

**HUD terms.** If HUD defines the term, HUD's definition is the entry's definition.

1. Look it up every time, even when you're sure, in HUD's current HMIS Data Standards Manual, Data
   Dictionary, Reporting Glossary or program manual. Read the data element's whole section, not only a
   glossary entry, which often leaves out exceptions. Don't write from memory.
2. Keep HUD's words for anything that decides who or what counts: "at least 4 separate occasions",
   "place not meant for human habitation", "at least 12 months". Rearranging a sentence is fine. Swapping in a
   simpler word changes the rule.
3. Keep every condition and exception, or say that the list is partial. If HUD has different rules for
   different cases, such as at project start and at a point in time, give each one or say which one you mean.
4. If HUD's documents disagree, leave the point out and raise it in the PR. Don't choose silently.

**Our terms**, such as data source, warehouse client and project group. HUD doesn't define these, so
say what the thing is in our system, from the code.

**What the app does.** Check it in the code, and keep it apart from the definition. "HUD defines X as
…" and "This report counts X by …" are separate statements, because the app can differ from HUD.

**Bugs stay out of entries.** A limit is behavior that is intended or accepted, and the entry can explain it.
A bug is behavior someone would fix, and it belongs in an issue. Don't describe the bug or a workaround, and
don't describe the intended behavior as if it worked. Leave out the affected detail, and tell the person
responsible for the entry so they can file an issue. If you can't tell whether something is a bug, ask.

**Screens.** A reader who can't find a button the entry names stops trusting the rest.

- Take every label from the source: HAML views and form definitions here, and the `hmis-frontend` repo
  for HMIS screens. Otherwise check the running app. Never guess a label.
- HMIS forms vary by installation. Describe the default form in `drivers/hmis/lib/form_data/default/`, and
  leave out anything only one installation has.
- Installations can rename many labels, through `_('…')` or `Translation.translate('…')`. Use the default text
  in the code, not a value from the dev database.
- Find the permission that guards the action, and the path to the screen from the main menu or another
  page the reader knows.
- Leave out anything you can't confirm, and say so in the PR.

## How to write it

- **Define, don't gesture.** In a concept entry, say what kind of thing it is, then what sets it apart.
- **Make each sentence stand alone.** Watch for "instead", "it", "this" and "here" with nothing before them to
  point to, above all in the first sentence.
- **State facts, not advice.** Don't say what suits a project, what's best, or how a community should
  work. HUD's requirements and its rules for choosing a response are facts: say they are HUD's.
- **Use one name for one thing**, and the full name before the acronym. Don't vary it for style.
- **Match the permission to the task**, in the reader's words, not its code name. If one permission covers more than its name says, give both: "You need permission to edit clients, which also lets you add them."
- **Describe what the reader sees**, not how it's built. No class, table or GraphQL names.
- **Put the condition or place before the action**, so that nobody acts before reading it: "If the client is already enrolled, select …", "On the **Complete Exit** tab, choose …".
- **Be specific about time and amount.** Replace "shortly", "regularly" or "as needed" with the time, number or condition. If it varies, say what it depends on. Keep HUD's wording in a HUD rule, even when it's vague.
- **Say what happens next** when a step's result isn't obvious, and what a delete leaves behind.
- **Copy UI labels exactly**, in bold. Steps start with a verb, after any condition or place, and use "select", not "click": "Select **Create Client**."
- **Use the same shape for the same content.** If one example is a table, so are its siblings.
- **List the choices** in a concept entry, or where the reader sets something up, when the list is short and fixed. "Such as" hides the one the reader needs.
- **Plain, present tense, "you" for the reader.** Short sentences are good until they drop a condition. Skip "please" and words such as easily, simply, seamless, powerful and robust.
- **Headings in sentence case**, named for the task ("Add a case note") or the reader's question ("Who is included").

These come from real review comments:

| Before | Problem | After |
|---|---|---|
| A place that the warehouse gets its data from, such as one HMIS. | Gestures at the term | The warehouse's representation of one system that supplies data, such as an HMIS. Each project, client, and enrollment belongs to a single data source. |
| Homeless here means living in … a place not meant for people to live in | Rewords HUD's criterion | … a place not meant for human habitation |
| It chooses the area's HMIS, and reports to HUD. | Too simple to be right | The CoC designates an HMIS Lead, the organization that operates its HMIS on its behalf. |
| Night-by-night suits large shelters where people come and go. | Advice | *(removed)* |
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

Skip one when:

- the step stays on a screen already shown, and nothing changes that the reader must notice
- the step already says all there is to see, such as a dialog with only a confirm button

Put each one right after the step it supports, cropped to the part that step is about. Someone has to retake
it when that part of the screen changes, so a tight crop also lasts longer.

The text must still work without the image, for readers who can't see it. Name the control and what to do
with it in the step, not only in the picture.

## Related

- [Knowledge Base](warehouse/kb.md): the format of an entry, and how the apps read and list entries
- [Introduction and Goals](../architecture/01-introduction.md#13-stakeholders): everyone the platform serves, including those who don't read the KB
- [Writing Feature Docs](writing-feature-docs.md): the guide for docs in `docs/features/`, whose readers work in the code
