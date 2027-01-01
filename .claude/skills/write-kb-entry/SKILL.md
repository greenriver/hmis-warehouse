---
name: write-kb-entry
description: Use when writing, rewriting or reviewing a knowledge base (KB) entry in kb/, including glossary definitions and how-to articles, or when addressing review feedback on one. Covers who the reader is, workflow vs concept entries, voice, screenshots, and using HUD's definitions.
---

# Write or review a KB entry

This skill covers how to do the work and report it. Two documents cover the entry itself:

- `docs/features/writing-kb-entries.md`, called "the guide" here, covers where an entry goes, what it says and
  how: the reader, workflow and concept entries, folders, names, topics, sources, voice, links and screenshots.
- `docs/features/warehouse/kb.md` covers the format: frontmatter fields, and the syntax for links, callouts and
  images.

To add glossary links across entries, use `review-kb-glossary`.

## Before you start

1. Read the guide and `kb.md` in full.
2. Read the two example entries that the guide names under "How to write it". They show the voice at full length.
3. Check what the user asked for:
   - **For a new entry,** follow every section below.
   - **For a change to an existing entry,** follow every section, and edit only the text that is wrong, incomplete or
     against the guide. Accurate wording may come from an earlier review, so it stays, even if you would have
     written it differently. If the user asks for a full rewrite, you can change all of it.
   - **For a review only,** follow the same sections without editing. Accurate wording stays here too. For each
     problem, report new wording, and check that wording as you would the original. Suggest screenshots and new entries instead of making them.

## 1. Settle the reader, type and name

1. Search `kb/` for entries that already cover the subject. If one does, tell the user before you write another.
2. Name the entry's reader and type from the guide.
3. List the words that reader would search with.
4. Check the title and the whole slug, including the folder, against "Title and slug" and "Where an entry
   goes" in the guide.

If an existing entry needs a new name or folder, propose it in your report, and ask before you rename or move the
file. Say whether the entry is already on `main`, and list what refers to the old slug, in `kb/` and in the code.

If you're given a support ticket or question, use it for the reader's words and for what goes wrong, not as a
source for claims. Names, client details and anything specific to one customer stay out of the entry and
the report.

If the entry lists both portals, follow "Entries shared by both apps" in the guide. Don't add material
that belongs to one app. Propose the entry it should go in. If it's already in the shared entry, leave it there
until the user agrees to the move.

If the entry is an HMIS workflow, look for the same task on https://help.openpathhmis.com before you write. An
article there shows what to cover. Check each of its steps against the current app before you use it.

## 2. Find the source of each claim

Follow "Where each claim comes from" in the guide. Where it says to raise something in the PR, put it in your report.

- **HUD terms:** use the `hmis-domain-knowledge` MCP tools if they're available, otherwise HUD's documents.
- **HMIS labels:** if `../hmis-frontend` is checked out, look there.
- **Review suggestions:** check these the same way as any other claim. If a suggestion conflicts with HUD or the
  code, write what's correct, and tell the user where you departed from the suggestion and why.
- **Bugs:** if the code looks wrong, describe the problem in your report. The user decides whether to file an issue or
  fix the code, so don't do either yourself.

## 3. Write it

Follow "How to write it" and "Screenshots" in the guide. To take a screenshot, follow
[references/screenshots.md](references/screenshots.md).

## 4. Check the entry

1. Check the draft against each rule in "How to write it".
2. Reread each sentence you added or changed, with the text around it. If the reader wouldn't miss the sentence, or
   it repeats something, cut it.
3. Have a fresh subagent read the entry as its reader, as described in "The reader's pass" below. You've read the
   sources, so you can fill a gap in the entry without noticing it.
4. Fix the problems it found that are in scope. Its answers show what the entry conveys, not what's true, so check any
   new claim as in section 2.
5. Check that the entry's text or `search_terms` contain the words the reader would search with.
6. Check each claim against its source again.
7. Run `rspec spec/models/kb`, which checks format and links.

Leave the changes uncommitted, so that the user can review them.

### The reader's pass

Use one new subagent for each entry, not a fork, which would inherit what you know. Run it once the draft is complete.
Don't tell it what you changed or what you're unsure of. Fill in this prompt:

```text
Role-play as <the reader, such as "a case manager who uses Open Path HMIS">. You know your work in homeless
services, but not this software. You came to this help page to <a real task or question, in the reader's words>.

Read <absolute path to the entry> from top to bottom, and view the images it shows. Don't open any other file, search
the code or look anything up. Ignore the frontmatter, except for the title and summary. Don't edit anything.

Use only what the page says to finish your task. For a how-to, walk through each step. For an explanation, apply
it to two or three realistic cases, including a borderline one.

Report, quoting the text each time:
- what you would do or conclude, in your own words
- where you got stuck or had to guess: which screen you're on, what to select, whether it worked, who it covers
- sentences you had to read twice, and terms you didn't know that the page doesn't explain or link
- anything you needed earlier than it appeared, and anything you didn't need
- questions you still have

Always give the first item. For the rest, report only what got in your way, and if nothing did, say so. For each
problem, say whether it could change your answer or only slowed you down. Don't suggest new wording.
```

Compare what it would do or conclude with what the sources say. If it got something wrong, the entry is unclear there,
even if the subagent didn't report a problem.

Run the pass once. After your fixes, reread the changed parts yourself. Run it again only if you rewrote most of the
entry. If you can't start a subagent, do the pass yourself and say so in your report.

## 5. Report

For each entry, give:

1. Its path, reader and type.
2. A verdict for the title and another for the slug, `keep` or `rename`, with the reason and any new name.
3. The table of claims.
4. The lists below the table.

The table has one row for each of these:

- the summary, checked against the full definition
- every definition, criterion, number, permission and statement about app behavior
- each screen, for the UI labels and menu path the entry gives for it

For each rule, check who and which projects it covers, as well as what it says.

| Claim | Source | Verdict |
|---|---|---|
| Four or more occasions in three years, totaling at least 12 months | HUD, LSA specifications §5.5 | matches |
| The HUD Chronic report uses the client's whole history | `HudChronicDefinition#months_12_homeless?` | wrong: it uses only enrollments open on the chosen date. Applied |
| HUD reports count a household as chronically homeless if any adult, or a head of household who is a minor, is | HUD, HMIS Standard Reporting Terminology Glossary, "Chronic Homelessness Status" | incomplete: that is the rule at a point in time, when the person must be chronically homeless on that date. At project start, any member who was present when the household entered can qualify it, and the household stops counting when they leave. Applied |
| Data source page, from **Data**, then **Data Sources**: **HUD CSV imports**, **Upload HUD HMIS CSV** | `app/models/menu/menu.rb`, `app/views/data_sources/_imports_card.haml` | matches |

The verdicts are:

- `matches`: the source says the same thing, with the same conditions, apart from any you left out under "How much to
  cover" in the guide.
- `wrong`: the source says something else. Give the new wording, and say whether you applied it.
- `incomplete`: a condition or exception is missing, or the statement is true for only some of the people or projects the
  rule covers. Give the new wording, and say whether you applied it. For app behavior, use `incomplete` only if the
  missing condition passes the test in "How much to cover". Otherwise use `matches`, and list the condition under
  "Left out or undecided".
- `conflict`: HUD's documents disagree with each other. Quote both, and leave the point out until the user decides.
- `unverified`: you couldn't confirm it. Say where you looked.

After the table, give the lists below. If a list is empty, leave it out and name it in a closing line, such as "Nothing
to report for suspected bugs or other entries."

- **Other text changes:** each change you made or propose that isn't in the table, with the new wording and the reason,
  such as the rule in "How to write it" that the old text broke
- **Suspected bugs,** for the user to file as issues: what happens, what should happen, where in the code, and what you
  left out of the entry because of it
- **Differences from HUD:** places where the app differs from HUD and it looks intended. If a difference doesn't look
  intended, list it as a suspected bug
- **Departures from review suggestions,** if the user gave you suggestions to address
- **Reader's pass:** the reader and task you gave the subagent, where it got stuck, guessed or reached a wrong
  conclusion, and what you changed or would change for each. Include any questions the reader would still have
- **Search words:** words you added to `search_terms`, and words the entry still doesn't contain
- **Screenshots:** for a workflow, each screen it crosses, with the screenshot added or suggested, or why it has none.
  For a concept, any screenshot added or suggested, and why
- **Material for one app:** for an entry with both portals, anything specific to one app, and the entry it should go in
- **Other entries** that now look out of date
- **Left out or undecided:** app conditions you left out under "How much to cover", and anything else the user needs to
  decide. Claims marked `conflict` or `unverified` are already in the table, so don't repeat them here
