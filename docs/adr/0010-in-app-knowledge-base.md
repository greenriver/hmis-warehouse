# ADR 0010: In-App Knowledge Base for User Help

## Status

- Current Status: Proposed
- Date of last update: 2026-12-31
- Decision-makers: OP team

## Context

We want a knowledge base that is accurate, actively developed, and well integrated
into the user experience. That takes two things the current help
does not give us:

- **Help that is maintained as part of building the product.** Help stays accurate
  only if updating it is a normal step in changing a feature: written by someone
  who knows the change, reviewed with it, and released with it. Today it lives
  apart from the code, so nothing in the development process prompts an update or
  checks that one was made.
- **Help that is available where the question comes up.** Users should be able to
  get from a screen or an unfamiliar term to the relevant help without leaving
  their work or searching a separate site. Today a Warehouse Help link opens a
  pop-up or an external page, and HMIS has no Help link at all.

How help works today:

- Each Warehouse Help link is a database record matched on controller path and
  action name. The stock records link to pages in the hmis-warehouse GitHub wiki.
- Installations can edit these records, but none has custom help content today.
- HMIS has no help pages. It has only short text next to some controls and form
  fields, with no place for longer explanations, such as how to complete a workflow.
  Some of that text is written into frontend components, so changing it takes a
  frontend code change.

Constraints:

- The Warehouse and HMIS have separate front ends and separate sign-ins. Being
  signed in to HMIS does not guarantee a warehouse session, so HMIS help can't
  depend on one.
- Installations run different features, such as HMIS, HMIS Coordinated Entry, and
  CAS.
- Where oauth2-proxy handles sign-in, serving a page without a login means adding it
  to the proxy's list of public routes.
- The hmis-warehouse repo is public.

## Decision

Build one help system, the knowledge base (KB), for the Warehouse and HMIS.

- **The repo is the source of truth.** Each entry is a markdown file in `kb/` in
  hmis-warehouse. Help changes in the same PR as the code it describes, and goes
  live when that code is deployed. The engineer making the change is responsible
  for the accuracy of its help, and the PR reviewer checks it. There is no
  separate approval step.
- **Each app presents help in its own interface.**
  - The Warehouse serves entries as pages under `/kb`, open to any logged-in user
    whatever their warehouse permissions.
  - HMIS gets entries through its GraphQL API and shows them inside HMIS. HMIS
    users never need to log in to the warehouse to read help.
- **`/kb` requires a login for now.** This is an MVP simplification that avoids
  opening public routes through oauth2-proxy. It is not a confidentiality
  requirement, and can be revisited.
- **File paths identify and categorize entries.** An entry's path inside `kb/` is its
  slug, and its folders are its categories, so there is no separate registry of
  entries to maintain. We are deferring aliases for old slugs until a published
  entry first needs to move.
- **Pages connect to help through topics.** A page names the topics it is about, and
  entries declare the topics they cover, so neither depends on where the other is.
- **Entries declare which apps and installation features they are for.** Installations
  run different features, and most HMIS users are not Warehouse users, so each app
  leaves the rest out of browsing, search, and in-app links. This is a relevance
  filter, not access control: a direct link still opens any entry.
- **Images live in the repo** alongside the entries. They must load for a user
  signed in to either app, without a warehouse login for HMIS users.
- **The KB replaces the old Warehouse help**, which will be removed. No installation
  has custom help content, so there is nothing to migrate and no reason to maintain
  two help systems for the long term.
- **Customization, if needed, is an overlay.** We are not building
  installation-specific content now, because no installation has any. If the need
  emerges, we plan to support it with database records layered over the `kb/`
  files, which remain the shared base. To keep that open, both
  apps should read entries through one lookup layer rather than from files
  directly, with the slug identifying the entry to override.

The KB adds to the inline helper text in HMIS and does not replace it. Linking HMIS
form fields to entries is outside this decision.

## Consequences

### Positive

- Updating help becomes part of shipping a change: code, help, and their review
  travel together, and git holds the history.
- Warehouse and HMIS users get help from one system, from the screen they are on,
  and an entry for both apps is written once.
- Every installation on a release has the same help text, matching that release.
- Pages and entries are loosely coupled: an entry can be added or split
  without editing the pages that point to it, provided its topics are kept.
- CI can catch broken links and invalid entries before release.
- Help is part of the open source project, so self-hosted installations and anyone
  exploring the code benefit from it too.

### Negative

- Fixing a typo takes a PR and a deploy. People who don't work in the repo need
  someone who does.
- Installations lose the ability to edit their own help, along with the `helps`
  records and the `can_edit_help` permission, unless the overlay is built.
- Moving a published entry breaks links to it until aliases are supported.
- Entries and images are publicly readable on GitHub even though `/kb` requires
  a login. They must never contain confidential or customer-specific information.
- An HMIS frontend change needs a second, linked PR in hmis-warehouse, deployed at
  about the same time.
- Help has two presentations to build and keep consistent, Warehouse pages and
  HMIS components.

## Alternatives Considered

- **Keep the `helps` records and wiki links (status quo).** Content is maintained
  outside the code PR, and matching on controller and action can't address HMIS
  screens, which are rendered by a separate front end.
- **Make the database the source of truth, with an admin editor.** Non-engineers could
  publish without a deploy, but content would drift between installations and from
  the code, and would skip PR review. An overlay limits those costs to the entries
  an installation chooses to override.
- **Use the WordPress site or another hosted help product.** Editing is easier, but
  content is versioned apart from releases, and can't be filtered by the features
  an installation uses without extra integration.
- **Keep content in its own repo.** This would treat both front ends equally, but
  every user-facing change would need a second PR, not just HMIS frontend ones.
- **Make `/kb` public.** Deferred, not rejected: it means opening routes through
  oauth2-proxy, which the MVP doesn't need.
- **Send HMIS users to `/kb` for full entries.** Less to build, but it takes users
  out of their work and can require a second login.
- **Link pages directly to slugs, without topics.** Simpler, but one page could not
  offer different entries for different features, such as referrals in CAS and in
  HMIS Coordinated Entry.
- **Store images in object storage.** This keeps binaries out of git, but separates
  an image from the PR and release it belongs to.

## Additional Info

- [Knowledge Base](../features/warehouse/kb.md): the entry format, and how entries are
  looked up
- [Writing KB Entries](../features/writing-kb-entries.md): where an entry goes, what it
  says and how
