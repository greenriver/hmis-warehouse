# Screenshots

"Screenshots" in `docs/features/writing-kb-entries.md` says which screens to show. This file covers how to take one that looks like production and stays easy to retake. "Images" in `docs/features/warehouse/kb.md` has the rules for image files.

## What a good screenshot looks like

- **Just the part of the page the step is about.** Leave out the app header, side navigation, footer, and environment banners unless the step tells the reader to click something in them. A form, a card, a table with a few rows, a dialog: crop to that, with a little margin.
- **Data that is clearly sample data but doesn't draw the eye.** The repo is public, so replace every client, staff, organization and project name on screen, and any other identifying detail such as a birth date, SSN or address. Use plain names like **Alex Sample**, **Jordan Example**, **Example Shelter**, **Sample Outreach Program**. Not jokes, not "Test Test", not names that could be a real person in a real program. Counts and dates that don't identify anyone can stay.
- **No development artifacts.** Dev data often ends names with `_` (`Jane_ Doe_`). Remove those. Also remove debug toolbars, "development" banners, and console overlays.
- **Readable at page width.** Use a standard desktop viewport, 1440×900, for every image, so they match each other and show the layout most readers see. Narrower windows wrap buttons and stretch controls. Avoid crops so wide that text becomes tiny when the page scales them down.

## Procedure

Take every screenshot with [scripts/capture.js](../scripts/capture.js). It runs the repo's `puppeteer` package at exactly 1440×900, whatever the size of your display, and there's no cursor or hover state to avoid. Use the Chrome browser tools only to explore the app.

1. **Check the local dev app.** Use the URLs and test logins the project gives for local development (the repo's or sandbox's README or credentials file). Only sign in to a local development host with test credentials. If the app isn't running or you can't sign in, stop and ask rather than working around it.
2. **Get to the state the step describes:** the dialog open, the toggle on, the table filtered. Use existing dev data where possible. If you need a record to exist, create it through the app on the local dev host with a sample name from above.
3. **Find the selectors** for the parts to show. Include the page heading, or enough around the control to show where it is. The HMIS frontend and the warehouse use different markup.
4. **Write a short script for the entry** in a temp folder, not the repo. The comment at the top of `capture.js` lists the options:

   ```js
   const { open } = require('/path/to/repo/.claude/skills/write-kb-entry/scripts/capture.js');

   open({ baseUrl: 'http://localhost:3000', sessionFile: `${__dirname}/session.json` }, async ({ page, go, shot }) => {
     await go('/data_sources/4/uploads');
     await shot(`${__dirname}/upload-hmis-csv-4.png`, ['h1', '.table-responsive'], {
       rename: { 'Hope House ES': 'Example Shelter' },
     });
   });
   ```

   Use `page` for clicks, typing and file uploads. To point at one small control, pass its selector as `outline`. Sign-in is built in for the warehouse only. For the HMIS frontend, sign in with `page` before you call `shot`.
5. **Run it** with `node`, with the test login in `DOCSHOT_EMAIL` and `DOCSHOT_PASSWORD`. Don't write the login into the script. Signing in ends the user's browser session for that login, so tell them. Later runs reuse `sessionFile`, which you delete when you finish.
6. **Check the output.** `underscoresRemoved` counts the cleanup, `renamed` counts each swap, and `renameMissing` lists rename keys that weren't found. A missing key usually means the key still has its underscores or doesn't match the page's spacing.
7. **Save into the docs tree.** Copy the saved file to `images/<entry-file-name>-<n>.png` beside the entry, where `<n>` counts up through the entry (1, 2, ...). Create `images/` if needed.
8. **Look at the saved image** with the Read tool before referencing it. Check for leftover underscores, real-looking names, page chrome, and cut-off controls. Retake it if any are there.

   Then look at it as a reader who has never seen the screen, and check for anything that would confuse them:
   - **Layout:** buttons that wrap, overlap or stretch, or text cut off mid-row.
   - **Orientation:** no page heading or nearby landmark to show where on the page this is.
   - **State:** a status, count or option that contradicts the entry, such as "processing..." on a paused import, zeros where the reader expects numbers, or an optional setting turned on.
   - **Labels:** wording that differs from the entry's, or from the same control in another image.
   - **Across the entry's images:** the same record with different dates, names or statuses.
   - **Edits:** anything you hid or changed that makes the page look different from the real one.

   Fix what comes from the setup, such as the window, crop or sample data, and retake it. If the app really looks that way, don't edit it out. Explain it in the entry if the reader needs to know, and list it in your report, as a suspected bug if it looks wrong.

## App-specific tips

These were found while taking screenshots; check them against the page, since markup changes.

- Warehouse dev pages: `capture.js` already hides `#non-production-warning` and `.profiler-results`.
- Tables built with ag-grid (the warehouse cohort table): the header row spans the whole grid, so crop to the last header cell and last row you want shown, not to the grid.

## Referencing images

Put the image right after the step it supports:

```markdown
3. Turn on the toggle next to each role to compare.

   ![Role toggles in the roles list](images/user-roles-and-permissions-1.png)
```

Indent the image under the list item so the numbering continues. Alt text is a short noun phrase naming what's shown.

When you update a page and a screenshot no longer matches the screen, retake it or remove it. Delete image files that no page references.
