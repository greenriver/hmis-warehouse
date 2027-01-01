---
name: write-kb-entry
description: Use when writing, rewriting or reviewing a knowledge base (KB) entry in kb/, including glossary definitions and how-to articles, or when addressing review feedback on one. Covers who the reader is, workflow vs concept entries, voice, screenshots, and using HUD's definitions.
---

# Write or review a KB entry

Read both of these in full before you start:

- `docs/features/writing-kb-entries.md` owns what an entry says and how: the reader, workflow and concept
  entries, sources, voice, and where screenshots belong.
- `docs/features/warehouse/kb.md` owns the format: folders, frontmatter, links, callouts and images.

This skill covers how to do the work and report it. To add glossary links across entries, use
`review-kb-glossary`.

When asked only to review, follow the same steps, but report new wording for each problem instead of
editing, and suggest screenshots or new entries instead of making them. Check the wording you propose as
you would the original.

When changing an existing entry, edit only what is wrong, incomplete or against the guide. Leave accurate text
alone, including wording you would have written differently, because it may come from an earlier review.
Rewrite the whole entry only if asked.

## 1. Settle the reader, type and name

Search `kb/` for entries that already cover the subject. If one does, tell the user before you write another.

Name the entry's reader and type from the guide, and list the words that reader would search with.

If you're given a support ticket or question, use it for the reader's words and for what goes wrong, not as a
source for claims. Keep names, client details and anything specific to one customer out of the entry and the report.

Check the title and the whole slug, including the folder, against "Title and slug" in the guide and "Where
an entry goes" in `kb.md`. Do this for existing entries too. Don't rename or move an existing file without
asking. Propose the new name in your report, say whether the entry is already on `main`, and list what refers
to the old slug, in `kb/` and in the code.

If the entry lists both portals, follow "Entries shared by both apps" in the guide. When you find material that
belongs to one app, don't add it. Propose where it goes. If it's already in the entry, leave it there until the
user agrees to the move.

Before writing an HMIS workflow, look for the same task on https://help.openpathhmis.com. If there's
an article, start from what it covers and check each step against the current app. Don't copy it
unchecked.

## 2. Find the source of each claim

Follow "Where each claim comes from" in the guide. Where it says to raise something in the PR, put it in
your report.

- **HUD terms:** use the `hmis-domain-knowledge` MCP tools if available, otherwise HUD's documents. If you
  can't reach a source, say so in your report.
- **HMIS labels:** look in `../hmis-frontend` if it's checked out.
- **Review suggestions:** check these the same way. If one conflicts with HUD or the code, write what's
  correct and tell the user where you departed from it and why.
- **Bugs:** when the code looks wrong, keep it out of the entry and put it in your report so the user can file
  an issue. Don't fix the code or file the issue yourself.

## 3. Write it

Follow "How to write it" in the guide, including its before and after examples. For a
workflow, list the screens it crosses and use "Screenshots" in the guide to decide which ones to show. To take
them, follow [references/screenshots.md](references/screenshots.md).

## 4. Check and report

Reread the draft once as the reader from step 1, against each rule in "How to write it". Look for questions
the entry leaves that reader with, and answer those that are in scope. Check that its text or `search_terms`
contain the words they would search with. Then check each claim against its source again.

Run `rspec spec/models/kb`, which checks format and links. Don't commit.

Report for each entry its path, reader and type. Give its title and its slug a verdict each, `keep` or `rename`,
with the reason and any new name. Then give one row for every definition, criterion, number,
permission and statement about app behavior. Add one row per screen for the UI labels and menu path the
entry gives for it:

| Claim | Source | Verdict |
|---|---|---|
| Four or more occasions in three years, totaling at least 12 months | HUD, LSA specifications §5.5 | matches |
| The HUD Chronic report uses the client's whole history | `HudChronicDefinition#months_12_homeless?` | wrong: it uses only enrollments open on the chosen date. Applied |
| HUD reports count a household as chronically homeless if any adult, or a head of household who is a minor, is | HUD, HMIS Standard Reporting Terminology Glossary, "Chronic Homelessness Status" | incomplete: the rule depends on the date. At project start, that person must have been present when the household entered, and the household stops counting when they leave. At a point in time, they must be chronically homeless on that date. Applied |
| Data source page, from **Data**, then **Data Sources**: **HUD CSV imports**, **Upload HUD HMIS CSV** | `app/models/menu/menu.rb`, `app/views/data_sources/_imports_card.haml` | matches |

Verdicts:

- `matches`
- `wrong` or `incomplete` (a condition or exception is missing). Give the new wording, and say whether you applied it
- `conflict`: HUD's documents disagree with each other. Leave the point out until the user decides, and quote both
- `unverified`: say where you looked

A claim or label with no row wasn't checked. After the table, give every list below, and write "none" for an
empty one:

- for an existing entry, each statement you removed or reworded, or propose to, and why
- wording that breaks the guide's "How to write it", with the new wording
- suspected bugs, for the user to file as issues: what happens, what should happen, where in the code, and what
  you left out of the entry because of it
- places where the app differs from HUD and it looks intended. List the rest as suspected bugs
- departures from review suggestions
- questions the reader would still have, search words you added to `search_terms`, and ones the entry still
  doesn't contain
- for a workflow, each screen it crosses, with the screenshot added or suggested, or why it has none. For a
  concept, any screenshot added or suggested, and why
- for an entry with both portals, anything specific to one app, and the entry it should go in
- other entries that now look out of date
- anything you left out because you couldn't confirm it, or that the user needs to decide
