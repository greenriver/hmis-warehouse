// Takes help-page screenshots of the local dev app at a fixed desktop size.
// Write a short script for the entry (in a temp folder, not the repo) that uses it:
//
//   const { open } = require('/path/to/repo/.claude/skills/write-kb-entry/scripts/capture.js');
//   open({ baseUrl: 'http://localhost:3000', sessionFile: '/tmp/x/session.json' }, async ({ page, go, shot }) => {
//     await go('/data_sources/4/uploads');
//     await shot('/tmp/x/upload-hmis-csv-4.png', ['h1', '.table-responsive']);
//   });
//
// go(path)                     opens a page of the app, signing in to the warehouse if it asks.
// shot(file, selectors, opts)  crops to the first match of each selector, plus padding.
//     rename, hide, css, outline  passed to docShot.prepare (see prepare_page.js).
//     padding                     pixels around the crop. Default 14.
// page                         the Puppeteer page, for clicks, typing and uploadFile.
//
// Sign-in reads DOCSHOT_EMAIL and DOCSHOT_PASSWORD. The session is kept in sessionFile, so
// later runs don't sign in again.
// Set CHROME_PATH to use a browser other than the installed Google Chrome.

const fs = require('fs');
const path = require('path');
const puppeteer = require('puppeteer');

const VIEWPORT = { width: 1440, height: 900 };
const HIDE = ['.profiler-results', '#non-production-warning'];
const LOCAL_HOST = /^(localhost|127\.0\.0\.1|\[::1\]|.+\.localhost|.+\.test)$/;
const helpers = fs.readFileSync(path.join(__dirname, 'prepare_page.js'), 'utf8');

async function open({ baseUrl, sessionFile }, run) {
  if (!LOCAL_HOST.test(new URL(baseUrl).hostname)) throw new Error(`Not a local development host: ${baseUrl}`);

  const installed = process.env.CHROME_PATH || '/usr/bin/google-chrome';
  const browser = await puppeteer.launch({
    defaultViewport: VIEWPORT,
    acceptInsecureCerts: true, // local hosts use self-signed certificates
    ...(fs.existsSync(installed) ? { executablePath: installed } : {}),
  });

  try {
    if (sessionFile && fs.existsSync(sessionFile)) {
      await browser.setCookie(...JSON.parse(fs.readFileSync(sessionFile, 'utf8')));
    }
    const page = await browser.newPage();

    const signIn = async () => {
      const { DOCSHOT_EMAIL: email, DOCSHOT_PASSWORD: password } = process.env;
      if (!email || !password) throw new Error('Set DOCSHOT_EMAIL and DOCSHOT_PASSWORD to sign in');
      await page.evaluate(() => document.querySelectorAll('details').forEach((d) => { d.open = true; }));
      await page.type('input[name="user[email]"]', email);
      await page.type('input[name="user[password]"]', password);
      await Promise.all([page.waitForNavigation(), page.keyboard.press('Enter')]);
      if (page.url().includes('/users/sign_in')) throw new Error('Sign-in failed');
      if (sessionFile) fs.writeFileSync(sessionFile, JSON.stringify(await browser.cookies()), { mode: 0o600 });
    };

    const go = async (to) => {
      const url = new URL(to, baseUrl).href;
      await page.goto(url);
      if (!page.url().includes('/users/sign_in')) return;
      await signIn();
      await page.goto(url);
    };

    const shot = async (file, selectors, { padding = 14, hide = [], css = '', ...prepare } = {}) => {
      await page.evaluate(helpers);
      const summary = await page.evaluate((opts) => {
        document.activeElement?.blur();
        return window.docShot.prepare(opts);
      }, { ...prepare, hide: [...HIDE, ...hide], css: `*, *::before, *::after { transition: none !important; animation: none !important; } ${css}` });

      const clip = await page.evaluate((list, pad) => {
        const rects = list.map((selector) => {
          const el = document.querySelector(selector);
          if (!el) throw new Error(`Nothing matches ${selector}`);
          return el.getBoundingClientRect();
        });
        const x = Math.max(0, Math.min(...rects.map((r) => r.left)) + window.scrollX - pad);
        const y = Math.max(0, Math.min(...rects.map((r) => r.top)) + window.scrollY - pad);
        return {
          x,
          y,
          width: Math.max(...rects.map((r) => r.right)) + window.scrollX + pad - x,
          height: Math.max(...rects.map((r) => r.bottom)) + window.scrollY + pad - y,
        };
      }, selectors, padding);

      await page.screenshot({ path: file, clip });
      console.log(file, JSON.stringify({ size: [clip.width, clip.height].map(Math.round), ...summary }));
    };

    await run({ page, go, shot });
  } finally {
    await browser.close();
  }
}

module.exports = { open };
