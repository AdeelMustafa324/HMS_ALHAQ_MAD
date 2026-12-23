// Run with npm run test:mobile:web after npm run care:build. Fictional records only.
import assert from 'node:assert/strict';
import {readFile} from 'node:fs/promises';
import {chromium} from 'playwright-core';

const catalog = JSON.parse(await readFile('build/workspaces.json', 'utf8'));
const roles = {
  admin: 'Administrator', receptionist: 'Receptionist', doctor: 'Doctor',
  nurse: 'Nurse', head_nurse: 'Head Nurse', lab: 'Laboratory', billing: 'Billing',
};
const origin = 'http://127.0.0.1:5244';
const desktop = {width: 1440, height: 1600};
const phone = {width: 320, height: 640};
const browser = await chromium.launch({channel: 'chrome', headless: true});
const errors = [];
let checks = 0;

async function checkRole(role, pages) {
  const page = await browser.newPage({viewport: desktop, serviceWorkers: 'block'});
  page.setDefaultTimeout(10000);
  page.on('pageerror', error => errors.push([role, error.message]));
  page.on('response', response => {
    if (!response.ok()) errors.push([role, response.status(), new URL(response.url()).pathname]);
  });
  await page.route('**/*', route => new URL(route.request().url()).origin === origin
    ? route.continue() : route.abort());
  const button = name => page.getByRole('button', {name, exact: true}).first();
  const open = async name => {
    await Promise.all([
      page.waitForResponse(response => response.url().includes('/notification_summary') && response.ok()),
      button(name).click(),
    ]);
    await page.waitForTimeout(300);
  };
  try {
    await page.goto(origin);
    await page.locator('flt-semantics-placeholder').evaluate(element => element.click());
    await open(roles[role]);
    for (const {title} of pages) {
      await page.setViewportSize(desktop);
      await open(title);
      for (const size of [desktop, phone]) {
        if (size === phone) {
          await page.setViewportSize(phone);
          await page.waitForTimeout(230);
        }
        const tree = await page.locator('body').ariaSnapshot();
        assert.ok(tree.includes(title), role + ' failed to open ' + title);
        // Match controlled workflow codes, not underscores in clinical notes or staff names.
        const codes = tree.match(/\b(?:none_known|nursing_task|in_progress|admission_approved|in_consultation|no_show|critical_high|critical_low|needs_assignment|review_pending|follow_up|consult_request|repeat_test|entered_in_error)\b|\d{4}-\d\d-\d\dT\d\d:\d\d/g);
        if (codes) errors.push([role, title, size.width, ...new Set(codes)]);
        checks++;
      }
    }
    console.log('Checked', role, pages.length, 'pages on phone and desktop');
  } finally {
    await page.close();
  }
}

try {
  for (const [role, pages] of Object.entries(catalog)) await checkRole(role, pages);
  assert.deepEqual(errors, []);
  console.log('PASS U05 /', checks, 'role page snapshots at 320 and 1440 px');
} finally {
  await browser.close();
}
