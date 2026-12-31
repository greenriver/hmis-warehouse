// Helpers for help-page screenshots in the local dev app.
//
// Pass this whole file to the browser's javascript tool once per page load. It installs
// `window.docShot`; later calls on the same page only need `docShot.<fn>(...)`.
// Navigating or reloading clears it. It changes only the DOM in this tab; reload to undo.
//
//   docShot.prepare({ rename, hide, css, outline })
//     Removes trailing "_" from names, then applies `rename`, hides `hide`, injects `css`,
//     and outlines `outline`. Returns a summary to check.
//       rename:  { 'Shown Name': 'Sample Name', ... } exact text swaps. Write the keys as
//                the names look after underscore cleanup ("Jane Doe", not "Jane_ Doe_").
//       hide:    CSS selectors to hide (page header, nav, footer, banners).
//       css:     extra CSS, e.g. to drop the left margin a hidden side nav leaves behind.
//       outline: selector of one element to outline in red, when the image exists to
//                show where a small control is.
//
//   docShot.scrollTo(selector, top = 24)
//     Scrolls the first match to `top` px from the viewport top without smooth scrolling,
//     padding the page bottom if it's too short to scroll that far. Returns the region.
//
//   docShot.regionFor(selector, padding = 16)
//     [x0, y0, x1, y1] around all matches, clipped to the viewport, for the zoom action.

(() => {
  const trailingUnderscore = /([A-Za-z0-9])_(?=$|[\s,.;:)\]'"/-])/g;

  function prepare({ rename = {}, hide = [], css = '', outline = null } = {}) {
    const summary = { underscoresRemoved: 0, renamed: {}, hidden: 0, outlined: false, renameMissing: [] };

    const fix = (text) => {
      let out = text.replace(trailingUnderscore, (_m, ch) => {
        summary.underscoresRemoved += 1;
        return ch;
      });
      for (const [from, to] of Object.entries(rename)) {
        if (out.includes(from)) {
          out = out.split(from).join(to);
          summary.renamed[from] = (summary.renamed[from] || 0) + 1;
        }
      }
      return out;
    };

    const walk = (root) => {
      const walker = document.createTreeWalker(root, NodeFilter.SHOW_TEXT);
      let node;
      while ((node = walker.nextNode())) {
        const next = fix(node.nodeValue);
        if (next !== node.nodeValue) node.nodeValue = next;
      }
      root.querySelectorAll('*').forEach((el) => el.shadowRoot && walk(el.shadowRoot));
    };
    walk(document.body);

    document.querySelectorAll('input, textarea').forEach((el) => {
      if (el.type === 'password' || el.type === 'hidden') return;
      const next = fix(el.value);
      if (next !== el.value) el.value = next;
    });
    document.querySelectorAll('[title], [placeholder], [aria-label]').forEach((el) => {
      ['title', 'placeholder', 'aria-label'].forEach((attr) => {
        const v = el.getAttribute(attr);
        if (v == null) return;
        const next = fix(v);
        if (next !== v) el.setAttribute(attr, next);
      });
    });

    hide.forEach((selector) => {
      document.querySelectorAll(selector).forEach((el) => {
        el.style.setProperty('display', 'none', 'important');
        summary.hidden += 1;
      });
    });

    if (css) {
      let style = document.getElementById('doc-shot-css');
      if (!style) {
        style = document.createElement('style');
        style.id = 'doc-shot-css';
        document.head.appendChild(style);
      }
      style.textContent = css;
    }

    if (outline) {
      const el = document.querySelector(outline);
      if (el) {
        el.style.setProperty('outline', '2px solid #d32f2f', 'important');
        el.style.setProperty('outline-offset', '2px', 'important');
        summary.outlined = true;
      }
    }

    summary.renameMissing = Object.keys(rename).filter((k) => !summary.renamed[k]);
    return summary;
  }

  function regionFor(selector, padding = 16) {
    const els = [...document.querySelectorAll(selector)];
    if (!els.length) return null;
    const rects = els.map((el) => el.getBoundingClientRect());
    const x0 = Math.max(0, Math.min(...rects.map((r) => r.left)) - padding);
    const y0 = Math.max(0, Math.min(...rects.map((r) => r.top)) - padding);
    const x1 = Math.min(window.innerWidth, Math.max(...rects.map((r) => r.right)) + padding);
    const y1 = Math.min(window.innerHeight, Math.max(...rects.map((r) => r.bottom)) + padding);
    return [Math.round(x0), Math.round(y0), Math.round(x1), Math.round(y1)];
  }

  function scrollTo(selector, top = 24) {
    const el = document.querySelector(selector);
    if (!el) return null;
    document.documentElement.style.setProperty('scroll-behavior', 'auto', 'important');
    const target = el.getBoundingClientRect().top + window.scrollY - top;
    const shortBy = target + window.innerHeight - document.documentElement.scrollHeight;
    if (shortBy > 0) {
      const current = parseFloat(getComputedStyle(document.body).paddingBottom) || 0;
      document.body.style.setProperty('padding-bottom', `${current + shortBy}px`, 'important');
    }
    window.scrollTo({ top: target, behavior: 'instant' });
    return regionFor(selector);
  }

  window.docShot = { prepare, regionFor, scrollTo };
  return 'docShot installed';
})();
