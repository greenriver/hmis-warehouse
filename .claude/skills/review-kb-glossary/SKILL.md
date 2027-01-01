---
name: review-kb-glossary
description: Use when asked to review how knowledge base (KB) entries in kb/ use the glossary, add glossary links to them, or find terms the glossary is missing, including after a batch of new KB entries is written. Optionally takes the entries or folder to cover.
---

# Review KB glossary use

**Scope:** the entries or folder the user names, otherwise all of `kb/` outside `kb/glossary/`. An
`index.md` isn't an entry. For a narrower scope, replace `kb` with its paths in the `find`
command and the two `grep -r` commands in step 1.

**Read "Glossary links" in `docs/features/warehouse/kb.md` first.** It says when and where to link.

## 1. Find the terms

```bash
# In-scope entries, then glossary titles
find kb -name '*.md' -not -name index.md -not -path 'kb/glossary/*' | sort
grep '^title:' kb/glossary/*.md
# Uses of one title: "Head of household (HoH)"
grep -rnwiE 'heads? of households?|HoHs?' kb --include='*.md' --exclude=index.md --exclude-dir=glossary
# Acronyms in use, to compare with the titles
grep -rohE '\b[A-Z]([a-z]?[A-Z])+s?\b' kb --include='*.md' --exclude=index.md --exclude-dir=glossary | sort | uniq -c | sort -rn
# Optional, when the scope is all of kb/: glossary entries that nothing outside the glossary links to
for f in kb/glossary/*.md; do grep -rqF "glossary/${f##*/}" kb --include='*.md' --exclude-dir=glossary || echo "$f"; done
```

- Repeat the third command for every title, with its name, acronym and plurals. Search for the
  singular "client ID" too, for the title "Client IDs".
- Ignore hits in frontmatter, headings, bold UI labels, code and existing links. An entry that
  already links to the glossary entry needs no further link to it.
- Ignore acronyms for file formats and everyday abbreviations, such as CSV and ID, and the callout
  markers NOTE and WARNING.
- In the last command's output, ignore `index.md`. The HMIS entry is expected there.

Then read every in-scope entry in full. The searches are only a starting point: they miss names that
wrap across lines and variants such as "chronically homeless".

## 2. Decide on each unlinked term

Read the glossary entry too, then link the term or skip it. Ask: would someone reading this page
follow it better, or avoid a mistake, by opening the definition? Linking every term is not the goal.

**Link** at the first use where the definition helps, which may not be the first use on the page. Link
a variant only if the glossary entry covers it and the page means the same thing.

**Skip** when:

- "HMIS" means the Open Path HMIS app, as it usually does.
- The word is part of a report name, a UI label or an example value.
- The page already explains the term as far as its reader needs.
- The page links to another entry that explains it.
- The page mentions the term only in passing.
- The glossary entry isn't for every app in the linking entry's `portals`.

Edit the entry directly. Turn the existing words into a relative link, and change the wording only
if the link can't work without it. For example, `kb/reports/public/state-dashboard.md` first mentions
the term in passing, so the link is at a later use:
`the client met HUD's definition of [chronically homeless](../../glossary/chronic-homelessness.md)`

## 3. Look for missing terms

In every in-scope entry, note terms, including acronyms, that a reader may not know and the page
doesn't explain. Search `kb/glossary/` for each one, not only the titles: `warehouse-client.md`
defines "source record". An entry that only lists a term, as `project-type.md` does with "street
outreach", doesn't explain it.

- **An entry explains it:** treat it like an unlinked term in step 2, and link to that entry if it helps.
- **No entry explains it, or the definition falls short:** propose a new entry or a change to the
  definition. Don't edit `kb/glossary/`; the user approves these first.

Search all of `kb/` for other uses, whatever the scope. A proposal names the entries that use the
term and says why their readers need it defined. Don't propose terms that don't meet that.

## 4. Validate and summarize

Run `rspec spec/models/kb/content_spec.rb` and fix any link it rejects. Don't commit or push. Report:

- **Coverage:** the number of in-scope entries, and that you read them all.
- **Links added:** the entry, the linked words and the glossary entry.
- **Terms proposed:** new entries and changed definitions, with the evidence from step 3.
- **Considered, not proposed:** terms from step 3 with a short reason, grouped. Every acronym that no
  title defines is linked, proposed or listed here, except those step 1 ignores.
- **Skipped:** the terms, grouped by reason, not one line per skip.
- **Checks:** the spec result.
