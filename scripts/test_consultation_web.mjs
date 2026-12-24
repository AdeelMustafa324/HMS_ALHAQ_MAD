// Exercise the phone workflow against a fresh memory-only practice server.
import assert from 'node:assert/strict';
import {mkdir, writeFile} from 'node:fs/promises';
import {chromium} from 'playwright-core';

const origin = 'http://127.0.0.1:5244';
const folder = 'build/consultation-check';
await mkdir(folder, {recursive: true});

const auth = await fetch(origin + '/auth/v1/token', {
  method: 'POST', redirect: 'error',
  body: JSON.stringify({email:'doctor@hms.local', password:'local-practice'}),
});
assert.equal(auth.status, 200);
const {access_token, user} = await auth.json();
async function list(schema, route) {
  const response = await fetch(origin + '/rest/v1/' + route, {
    headers: {Authorization: 'Bearer ' + access_token, 'Accept-Profile': schema},
    redirect: 'error',
  });
  assert.ok(response.ok);
  return response.json();
}

const queue = () => list('patient', 'encounter_board?doctor_id=eq.' + user.id);
const active = async () => (await queue()).filter(v => v.queue_status === 'in_consultation');
const byId = async id => (await queue()).find(v => v.id === id);
const [current] = await active();
const waiting = (await queue()).filter(v => v.queue_status === 'waiting');
const first = waiting.find(v => v.mr_number === 'MR-2026-000039');
const next = waiting.find(v => v.mr_number === 'MR-2026-000036');
assert.equal(current.mr_number, 'MR-2026-000029', 'Use a fresh demonstration database');
assert.ok(first && next);
const browser = await chromium.launch({channel: 'chrome', headless: true});
const page = await browser.newPage({
  viewport: {width: 390, height: 844},
  deviceScaleFactor: 2, hasTouch: true, serviceWorkers: 'block',
});
const errors = [], writes = [];
page.setDefaultTimeout(15000);
page.on('pageerror', error => errors.push(error.message));
page.on('response', response => {
  if (!response.ok()) errors.push(response.status() + ' ' + new URL(response.url()).pathname);
});
page.on('request', request => {
  if (request.url().endsWith('/rpc/hms_command')) writes.push(request.postDataJSON());
});
await page.route('**/*', route => new URL(route.request().url()).origin === origin
    ? route.continue() : route.abort());
const settle = (ms=460) => page.waitForTimeout(ms);
const body = () => page.locator('body').ariaSnapshot();
const button = name => page.getByRole('button', {name, exact:true}).first();
async function click(name, ms) {
  await button(name).click();
  await settle(ms);
}
async function capture(label) {
  const text = await body();
  await writeFile(folder + '/' + label + '.txt', text);
  await page.screenshot({path: folder + '/' + label + '.png', timeout: 30000});
  assert.doesNotMatch(text, /\b[0-9a-f]{8}-(?:[0-9a-f]{4}-){3}[0-9a-f]{12}\b/i);
  return text;
}
async function search(mr) {
  if (await button('Clear search').count()) await click('Clear search');
  const box = page.getByRole('textbox', {name: 'Search all records'}).first();
  await box.click();
  await settle(240);
  await page.keyboard.press('Control+A');
  await page.keyboard.type(mr, {delay: 26});
  await page.keyboard.press('Enter');
  await settle(850);
}

try {
  await page.goto(origin);
  await page.locator('flt-semantics-placeholder').evaluate(e => e.click());
  await click('Doctor', 900);
  // A search for another patient must never hide the current consultation.
  await search(first.mr_number);
  const pinned = await capture('case-pinned');
  assert.ok(pinned.includes(current.mr_number) && pinned.includes(first.mr_number));
  assert.ok(!pinned.includes(next.mr_number));
  await click('Call patient');
  assert.ok((await body()).includes(first.mr_number));
  assert.equal(writes.length, 0);
  await click('Call patient', 1000);
  const blocked = await capture('case-conflict');
  assert.match(blocked, /One consultation is open/);
  assert.ok(blocked.includes(current.mr_number));
  assert.equal((await byId(first.id)).queue_status, 'called');
  assert.deepEqual(writes.map(w => w.p_action), ['call']);
  assert.equal(writes[0].p_payload.id, first.id);
  await click('Resume current visit');
  await capture('case-resume');
  await click('Complete visit', 700);
  assert.ok((await capture('case-outcome')).includes(current.mr_number));
  assert.equal(writes.length, 1);
  await click('Confirm', 1000);
  assert.equal(writes.at(-1).p_payload.id, current.id);
  assert.equal((await byId(current.id)).status, 'completed');
  assert.equal((await active()).length, 0);
  console.log('PASS a second patient stays Called until the existing consultation is explicitly completed');

  await search(next.mr_number);
  const waitingText = await capture('case-waiting');
  assert.ok(waitingText.includes(next.mr_number));
  await click('Call patient');
  await capture('case-call');
  await click('Call patient', 1000);
  assert.equal((await byId(next.id)).queue_status, 'called');
  const called = await capture('case-called');
  assert.ok(called.includes(next.mr_number));
  await click('Start consultation', 1100);
  const started = await capture('case-started');
  assert.match(started, /Consultation started/);
  assert.ok(started.includes(next.mr_number));
  assert.deepEqual((await active()).map(v => v.id), [next.id]);
  assert.deepEqual(writes.map(w => w.p_action), ['call', 'complete_visit', 'call', 'start_consultation']);
  assert.ok(writes.slice(-2).every(w => w.p_payload.id === next.id));
  console.log('PASS call and start target the same encounter on a 390 px phone');

  await click('Write note', 900);
  await capture('case-note');
  const content = 'Fictional consultation for the selected encounter.';
  await page.getByRole('textbox', {name:/Clinical note/}).click();
  await settle(220);
  await page.keyboard.insertText(content);
  await settle(600);
  await click('Save draft', 1100);
  await button('Confirm').waitFor({state: 'visible'});
  const review = await capture('case-review');
  assert.ok(review.includes(content) && review.includes(next.mr_number));
  assert.equal(writes.at(-1).p_action, 'save_note');
  assert.equal(writes.at(-1).p_payload.encounter_id, next.id);
  await click('Confirm', 1000);
  const notes = await list('clinical', 'note_board?encounter_id=eq.' + next.id);
  const signed = notes.find(n => n.content === content);
  assert.ok(signed.signed_at);
  assert.equal(writes.at(-1).p_action, 'sign_note');
  assert.equal(writes.at(-1).p_payload.id, signed.id);
  await page.setViewportSize({width: 320, height: 640});
  await settle(540);
  await page.getByRole('button', {name:/Current consultation .*Resume/}).click();
  await settle(550);
  await capture('case-small');
  await click('Complete visit', 750);
  await click('Confirm', 900);
  assert.equal((await byId(next.id)).status, 'completed');
  assert.equal((await byId(first.id)).queue_status, 'called');
  assert.equal((await active()).length, 0);
  assert.deepEqual(writes.map(w => w.p_action), [
    'call', 'complete_visit', 'call', 'start_consultation', 'save_note', 'sign_note', 'complete_visit',
  ]);
  assert.deepEqual(errors, []);
  console.log('PASS signed note, resume and completion at 320 px, no other patient changed');
} catch (error) {
  console.error('Workflow error', error.message);
  console.error((await body().catch(() => 'No page snapshot')).slice(-1400));
  await capture('case-fail').catch(() => {});
  throw error;
} finally {
  await browser.close();
}
