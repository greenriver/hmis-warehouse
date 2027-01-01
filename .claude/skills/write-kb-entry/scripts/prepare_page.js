// Helpers for help-page screenshots in the local dev app.
//
// capture.js loads this into the page before each screenshot. It installs `window.docShot`.
// It changes only the DOM of the open page.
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

  window.docShot = { prepare };
  return 'docShot installed';
})();
