# Screenshots

Take a screenshot only after deciding it passes the test in "When to add a screenshot" in `docs/features/writing-kb-entries.md`. This file covers how to take one that looks like production and stays easy to retake. "Images" in `docs/features/warehouse/kb.md` has the rules for image files.

## What a good screenshot looks like

- **Just the part of the page the step is about.** Leave out the app header, side navigation, footer, and environment banners unless the step tells the reader to click something in them. A form, a card, a table with a few rows, a dialog: crop to that, with a little margin.
- **Data that is clearly sample data but doesn't draw the eye.** The repo is public, so replace every client, staff, organization and project name on screen, and any other identifying detail such as a birth date, SSN or address. Use plain names like **Alex Sample**, **Jordan Example**, **Example Shelter**, **Sample Outreach Program**. Not jokes, not "Test Test", not names that could be a real person in a real program. Counts and dates that don't identify anyone can stay.
- **No development artifacts.** Dev data often ends names with `_` (`Jane_ Doe_`). Remove those. Also remove debug toolbars, "development" banners, and console overlays.
- **Readable at page width.** Keep the browser at a consistent size (about 1280×800) so images across pages match. Avoid crops so wide that text becomes tiny when the page scales them down.

## Procedure

Use the Chrome browser tools (load the `claude-in-chrome` skill first if you haven't).

1. **Open the local dev app.** Use the URLs and test logins the project gives for local development (the repo's or sandbox's README or credentials file). Only sign in to a local development host with test credentials. If the app isn't running or you can't sign in, stop and ask rather than working around it.
2. **Get to the state the step describes:** the dialog open, the toggle on, the table filtered. Use existing dev data where possible. If you need a record to exist, create it through the app on the local dev host with a sample name from above.
3. **Set the viewport** to about 1280×800 with `resize_window`.
4. **Install the helpers.** Read `scripts/prepare_page.js` and pass its full contents to `javascript_tool`. It installs `window.docShot` for this page load. Calls after that only need `docShot.<fn>(...)`. Reinstall after any navigation or reload.
5. **Find the selectors.** Inspect the page for the target element and for the chrome to hide. The HMIS frontend and the warehouse use different markup. If hiding a side nav leaves an empty column or a dark background, also pass `css` that resets the content's left margin or padding and the background.
6. **Prepare, position, and capture in one burst.** The page is a live app. Hover, typing, and refetches put the original text back, and some pages redraw on a timer (the warehouse cohort table redraws about every 10 seconds). So do these back to back, with nothing in between:
   1. Move the mouse to an empty area outside the target with the `computer` tool's `hover` action, so no cursor, tooltip, or hover state lands in the image.
   2. In one `javascript_tool` call, prepare and position:

      ```js
      const summary = docShot.prepare({
        rename: { 'Marisol Ortega': 'Alex Sample', 'Hope House ES': 'Example Shelter' },
        hide: ['header', 'nav', 'footer', '[role="banner"]'],
        css: '.main-content { margin-left: 0 !important; }',
      });
      ({ summary, region: docShot.scrollTo('#target-selector') })
      ```

   3. Capture with the `computer` tool's `zoom` action, passing the returned `region` and `save_to_disk: true`. For a full-content view with the chrome hidden, use `screenshot` with `save_to_disk: true`.

   Check the summary: `underscoresRemoved` counts the cleanup, `renamed` counts each swap, and `renameMissing` lists rename keys that weren't found. A missing key usually means the key still has its underscores or doesn't match the page's spacing. If the page redrew before the capture, run step 6 again.
7. **Save into the docs tree.** Copy the saved file to `images/<entry-file-name>-<n>.png` beside the entry, where `<n>` counts up through the entry (1, 2, ...). Create `images/` if needed.
8. **Look at the saved image** with the Read tool before referencing it. Check for leftover underscores, real-looking names, page chrome, the mouse cursor, cut-off controls, hover tooltips, and focus rings. Retake it if any are there.
9. **Reload the tab** when done so the DOM edits don't confuse later work.

## App-specific tips

These were found while taking screenshots; check them against the page, since markup changes.

- Warehouse dev pages: also hide `#non-production-warning` and `.profiler-results`.
- Tables built with ag-grid (the warehouse cohort table): the header row spans the whole grid, so crop with `regionFor('.ag-header-cell, .ag-row')` to fit the columns actually shown.

## Referencing images

Put the image right after the step it supports:

```markdown
3. Turn on the toggle next to each role to compare.

   ![Role toggles in the roles list](images/user-roles-and-permissions-1.png)
```

Indent the image under the list item so the numbering continues. Alt text is a short noun phrase naming what's shown.

When you update a page and a screenshot no longer matches the screen, retake it or remove it. Delete image files that no page references.
