---
name: write-kb-entry
description: Use when writing, rewriting or reviewing a knowledge base (KB) entry in kb/, including glossary definitions and how-to articles, or when addressing review feedback on one. Covers who the reader is, workflow vs concept entries, voice, screenshots, and using HUD's definitions.
---

# Write or review a KB entry

Read `docs/features/warehouse/kb.md` first. It owns the format: folders, frontmatter, links, callouts
and images. This skill covers what the entry says and how. To add glossary links across entries, use
`review-kb-glossary` if it's available.

KB entries cover the warehouse and HMIS. CAS and OP Analytics have no place in `kb/`, so ask before
writing about them.

When asked only to review, follow the same steps, but report new wording for each problem instead of
editing. Check the wording you propose as you would the original. Propose a full rewrite only if asked, or
if most of the entry changes.

## 1. Name the reader

The entry's `portals` say who reads it:

| Portal | Reader | Usually wants to |
|---|---|---|
| `hmis` | Staff who enter client data: case managers, outreach and shelter workers, intake staff. Also local HMIS administrators | Finish a task, or know what a field is asking |
| `warehouse` | People who run reports, check data quality or manage access: CoC and agency administrators, analysts | Know what a number means, or set something up |
| both | Either. Most HMIS users don't use the warehouse | Know what a term means |

These readers are professionals in homeless services. They know their work, but not the software. They
want to find the right screen, do the task and get back to work. Being precise helps them more than
being simple: use the field's terms, and define the ones that need it.

Entries are public and serve every installation. Leave out customer names, local policy and real data.

## 2. Pick one type

| | Workflow | Concept |
|---|---|---|
| Answers | "How do I do this?" | "What is this, and how does it affect me?" |
| Examples | `kb/imports-and-exports/imports/upload-hmis-csv.md` | Everything in `kb/glossary/` |
| Summary | The reader's task or situation, in their words, and what the feature does about it | The definition |
| Body opens with | What the reader needs first: permissions, and anything that must already exist | What the definition leaves out |
| Rest of the body | A section per task, in the order the reader meets them: open, create, change, delete. Numbered steps, one action each | Criteria as a list, kinds or parts as a table, then where the reader meets it in the app |
| Leaves out | Full definitions. Explain a term in a few words if the step needs it, and link to the concept | Steps. Link to the workflow |
| Truth comes from | The screens and the code behind them | HUD for HUD's terms, the code for ours |

A workflow entry can have a short concept section when the reader can't do the task well without it, such as
which record is kept in a merge. Name it for the reader's question, put it before the steps it explains,
and keep it to what changes how they act or read the screen. If other entries need the same explanation,
make it its own entry, or propose one when only reviewing. An entry can also be all concept, such as how a report counts clients. Don't invent
steps for it.

**How much to cover.** The user can ask for low, medium or high detail. Medium is the default.

- **Low:** the usual path, and who can do it.
- **Medium:** also name what varies with a setting, permission or custom form, without walking through it.
- **High:** also cover the main alternate paths and edge cases, each in its own section.

The task decides the number of steps. Don't merge or drop steps to be short, or pad to be long. In a
workflow entry, explain a field's responses only where choosing wrongly is easy, and link to the concept
for the rest. What you do say about a HUD rule must still be complete.

Before writing an HMIS workflow, look for the same task on https://help.openpathhmis.com. If there's
an article, start from what it covers and check each step against the current app. Don't copy it
unchecked.

## 3. Find the source of each claim

**HUD terms.** If HUD defines the term, HUD's definition is the entry's definition.

1. Look it up every time, even when you're sure. Use the `hmis-domain-knowledge` MCP tools if
   available. Otherwise use HUD's current HMIS Data Standards Manual, Data Dictionary, Reporting
   Glossary or program manual. Read the data element's whole section, not only a glossary hit, which
   often leaves out exceptions. If you can't reach a source, say so in your report. Don't write from memory.
2. Keep HUD's words for anything that decides who or what counts: "indefinite and impairing", "place not
   meant for human habitation", "at least 12 months". Rearranging a sentence is fine. Swapping in a
   simpler word changes the rule.
3. Keep every condition and exception, or say that the list is partial.
4. If HUD's documents disagree, report it. Don't choose silently.

**Our terms**, such as data source, warehouse client and project group. HUD doesn't define these, so
say what the thing is in our system, from the code.

**What the app does.** Check it in the code, and keep it apart from the definition. "HUD defines X as
…" and "This report counts X by …" are separate statements, because the app can differ from HUD.

**Screens.** A reader who can't find a button the entry names stops trusting the rest.

- Take every label from the source: HAML views and form definitions here, and the HMIS frontend in
  `../hmis-frontend` if it's checked out. Otherwise check the running app. Never guess a label.
- HMIS forms vary by installation. Describe the default form in `drivers/hmis/lib/form_data/default/`, and
  leave out anything only one installation has.
- Installations can rename many labels, through `_('…')` or `Translation.translate('…')`. Use the default text
  in the code, not a value from the dev database.
- Find the permission that guards the action, and the path to the screen from the main menu or another
  page the reader knows.
- Leave out anything you can't confirm, and list it in your report.

**Review suggestions.** Check these the same way. If a suggestion conflicts with HUD or the code, write
what's correct and tell the user where you departed from it and why.

## 4. Write it

- **Define, don't gesture.** In a concept entry, say what kind of thing it is, then what sets it apart.
- **Make each sentence stand alone.** Watch for "instead", "it", "this" and "here" with nothing before them to
  point to, above all in the first sentence.
- **State facts, not advice.** Don't say what suits a project, what's best, or how a community should
  work. HUD's requirements and its rules for choosing a response are facts: say they are HUD's.
- **Use one name for one thing**, and the full name before the acronym. Don't vary it for style.
- **Match the permission to the task**, in the reader's words, not its code name. If one permission covers more than its name says, give both: "You need permission to edit clients, which also lets you add them."
- **Describe what the reader sees**, not how it's built. No class, table or GraphQL names.
- **Say what happens next** when a step's result isn't obvious, and what a delete leaves behind.
- **Copy UI labels exactly**, in bold. Steps start with a verb, and use "select", not "click": "Select **Create Client**."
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

## 5. Add a screenshot only if words aren't enough

Someone has to retake every screenshot when the screen changes, so the default is none. Add one only for:

- a control that's hard to describe or find, such as an unlabeled icon
- a layout the reader must recognize because the text refers to its parts
- a result, when it isn't obvious that the task worked

To take one, follow [references/screenshots.md](references/screenshots.md). The text must still work without
the image, for readers who can't see it. If "Images" in `kb.md` says that the apps don't display images yet or
that the validator rejects them, add the image anyway and say so in your report.

When only reviewing, suggest screenshots instead of taking them.

## 6. Check and report

Reread the draft once as the reader from step 1, then check each claim against its source again.

Run `rspec spec/models/kb`. If `spec/models/kb/content_spec.rb` isn't on this branch, say that format
and links weren't checked. A link to an entry on a later branch of the same stack is fine; name it. Don't commit.

Report for each entry its path, reader and type, then one row for every definition, criterion, number,
permission and statement about app behavior:

| Claim | Source | Verdict |
|---|---|---|
| Four or more occasions in three years, totaling at least 12 months | HUD, LSA specifications §5.5 | matches |
| The HUD Chronic report uses the client's whole history | `HudChronicDefinition#months_12_homeless?` | wrong: it uses only enrollments open on the chosen date. Applied |

Verdicts:

- `matches`
- `wrong` or `incomplete` (a condition or exception is missing). Give the new wording, and say whether you applied it
- `conflict`: HUD's documents disagree with each other
- `unverified`: say where you looked

A claim with no row wasn't checked. After the table, list:

- wording problems from step 4, with the new wording
- places where the app differs from HUD
- departures from review suggestions
- screenshots added or suggested, and why each is needed
- other entries that now look out of date
- anything you left out because you couldn't confirm it, or that the user needs to decide
