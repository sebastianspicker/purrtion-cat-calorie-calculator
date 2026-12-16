import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { PlanStore } from '../../../dist/web/apps/web/src/store.js';
const sample = JSON.parse(readFileSync(new URL('../../../shared/default-plan.json', import.meta.url), 'utf8'));
const KEY = 'purrtion.plan.v2', LEGACY_KEY = 'purrtion.plan.v1';
const v1Sample = JSON.parse(readFileSync(new URL('../../../packages/core/test/fixtures/golden-cases-v1.json', import.meta.url), 'utf8'))[0].plan;
function storage(initial = {}) {
  const map = new Map(Object.entries(initial));
  Object.defineProperty(globalThis, 'localStorage', { configurable: true, value: {
    getItem: key => map.get(key) ?? null,
    setItem: (key, value) => map.set(key, String(value)),
    removeItem: key => map.delete(key),
  } });
  return map;
}
test('browser store: sample stays local in memory until an explicit save', () => {
  const map = storage(); const store = new PlanStore(sample);
  assert.deepEqual(store.plan, sample); assert.equal(map.size, 0);
  store.plan.cats[0].name = 'Changed'; assert.notEqual(sample.cats[0].name, 'Changed');
});
test('browser store: restore a saved versioned plan', () => {
  const next = structuredClone(sample); next.cats[0].name = 'Saved name';
  storage({[KEY]: JSON.stringify(next)});
  assert.equal(new PlanStore(sample).plan.cats[0].name, 'Saved name');
});
test('browser store: a saved plan loads with values rounded to what the fields accept', () => {
  const next = structuredClone(sample); next.cats[0].extraKcal = 12.3456; next.cats[0].weightKg = 4.12345;
  storage({[KEY]: JSON.stringify(next)});
  const cat = new PlanStore(sample).plan.cats[0];
  assert.deepEqual([cat.extraKcal, cat.weightKg], [12.35, 4.123]);
});
test('browser store: commit persists a validated independent copy', () => {
  const map = storage(); const store = new PlanStore(sample); const next = structuredClone(sample);
  next.cats[0].extraKcal = 20; store.commit(next); next.cats[0].extraKcal = 100;
  assert.equal(store.plan.cats[0].extraKcal, 20);
  assert.equal(JSON.parse(map.get(KEY)).cats[0].extraKcal, 20);
});
test('browser store: invalid candidate changes neither saved nor in-memory data', () => {
  const map = storage({[KEY]: JSON.stringify(sample)}); const store = new PlanStore(sample);
  const next = structuredClone(sample); next.cats[0].targetKcal = -1;
  assert.throws(() => store.commit(next)); assert.deepEqual(store.plan, sample);
  assert.deepEqual(JSON.parse(map.get(KEY)), sample);
});
test('browser store: damaged data is retained until explicitly replaced and backed up', () => {
  const map = storage({[KEY]: 'broken'}); const store = new PlanStore(sample);
  assert.equal(store.recoveryMode, true); assert.equal(store.damagedJSON(), 'broken');
  store.commit(sample); assert.equal(map.get(KEY), 'broken');
  store.commit(sample, true);
  assert.equal(map.get(KEY + '.recovery'), 'broken'); assert.equal(store.recoveryMode, false);
  assert.deepEqual(JSON.parse(map.get(KEY)), sample);
});
test('browser store: disabled storage degrades to explicit in-memory-only mode', () => {
  Object.defineProperty(globalThis, 'localStorage', {configurable: true, get() { throw new Error('Denied'); }});
  const store = new PlanStore(sample); assert.equal(store.notice, 'storage-unavailable');
  const next = structuredClone(sample); next.cats[0].extraKcal = 10; store.commit(next);
  assert.equal(store.plan.cats[0].extraKcal, 10); assert.equal(store.notice, 'save-failed');
});
test('browser store: a failed backup never overwrites damaged saved data', () => {
  const map = storage({[KEY]: 'broken'}); const store = new PlanStore(sample);
  localStorage.setItem = () => { throw new Error('Quota exceeded'); };
  store.commit(sample, true); assert.equal(map.get(KEY), 'broken');
  assert.equal(store.recoveryMode, true); assert.equal(store.notice, 'save-failed');
});
test('browser store: falls back to the v1 key, migrates in memory, and never deletes it', () => {
  const legacy = structuredClone(v1Sample); legacy.cats[0].name = 'Legacy name';
  const map = storage({[LEGACY_KEY]: JSON.stringify(legacy)}); const store = new PlanStore(sample);
  assert.equal(store.plan.schemaVersion, 2); assert.equal(store.plan.cats[0].name, 'Legacy name');
  assert.equal(store.plan.cats[0].balanceFoodId, 'dry'); assert.equal(store.recoveryMode, false);
  const next = structuredClone(store.plan); next.cats[0].extraKcal = 5; store.commit(next);
  assert.equal(JSON.parse(map.get(KEY)).schemaVersion, 2); assert.equal(JSON.parse(map.get(KEY)).cats[0].extraKcal, 5);
  assert.equal(map.get(LEGACY_KEY), JSON.stringify(legacy));
});
test('browser store: the v2 key wins over the v1 key', () => {
  const legacy = structuredClone(v1Sample); legacy.cats[0].name = 'Legacy name';
  const current = structuredClone(sample); current.cats[0].name = 'Current name';
  storage({[LEGACY_KEY]: JSON.stringify(legacy), [KEY]: JSON.stringify(current)});
  assert.equal(new PlanStore(sample).plan.cats[0].name, 'Current name');
});
test('browser store: damaged v1 data enters recovery mode without touching the v1 key', () => {
  const map = storage({[LEGACY_KEY]: 'broken'}); const store = new PlanStore(sample);
  assert.equal(store.recoveryMode, true); store.commit(sample, true);
  assert.equal(map.get(LEGACY_KEY), 'broken'); assert.equal(map.get(KEY + '.recovery'), 'broken');
  assert.deepEqual(JSON.parse(map.get(KEY)), sample);
});
test('browser store: another tab’s save is reloaded when nothing is being edited', () => {
  storage(); const store = new PlanStore(sample);
  const other = structuredClone(sample); other.cats[0].name = 'Renamed elsewhere';
  assert.equal(store.external(KEY, JSON.stringify(other), false), 'reloaded');
  assert.equal(store.plan.cats[0].name, 'Renamed elsewhere'); assert.equal(store.notice, '');
});
test('browser store: another tab’s save with a dirty form keeps memory and warns before overwriting', () => {
  const map = storage(); const store = new PlanStore(sample);
  const other = structuredClone(sample); other.cats[0].name = 'Renamed elsewhere';
  map.set(KEY, JSON.stringify(other));
  assert.equal(store.external(KEY, JSON.stringify(other), true), 'conflict');
  assert.equal(store.plan.cats[0].name, sample.cats[0].name); assert.equal(store.notice, 'external-conflict');
  const mine = structuredClone(sample); mine.cats[0].extraKcal = 15; store.commit(mine);
  assert.equal(store.notice, ''); assert.equal(JSON.parse(map.get(KEY)).cats[0].extraKcal, 15);
});
test('browser store: unrelated keys, removals and identical plans are ignored', () => {
  storage(); const store = new PlanStore(sample);
  assert.equal(store.external('purrtion.locale', 'de', false), 'ignored');
  assert.equal(store.external(KEY, null, false), 'ignored');
  assert.equal(store.external(null, null, false), 'ignored');
  assert.equal(store.external(KEY, JSON.stringify(sample), true), 'ignored');
  assert.equal(store.notice, ''); assert.deepEqual(store.plan, sample);
});
test('browser store: unreadable data from another tab enters recovery and is not overwritten', () => {
  const map = storage(); const store = new PlanStore(sample);
  map.set(KEY, 'broken');
  assert.equal(store.external(KEY, 'broken', false), 'unreadable');
  assert.equal(store.recoveryMode, true); assert.equal(store.damagedJSON(), 'broken');
  store.commit(sample); assert.equal(map.get(KEY), 'broken');
});
test('browser store: commit reports whether the plan was persisted', () => {
  const map = storage(); const store = new PlanStore(sample); const next = structuredClone(sample);
  next.cats[0].extraKcal = 20; assert.equal(store.commit(next), true); assert.equal(JSON.parse(map.get(KEY)).cats[0].extraKcal, 20);
  localStorage.setItem = () => { throw new Error('Quota exceeded'); };
  next.cats[0].extraKcal = 30; assert.equal(store.commit(next), false);
  assert.equal(store.notice, 'save-failed'); assert.equal(store.plan.cats[0].extraKcal, 30);
});
test('browser store: commit returns false in recovery mode and true once the damaged data is replaced', () => {
  const map = storage({[KEY]: 'broken'}); const store = new PlanStore(sample);
  assert.equal(store.commit(sample), false); assert.equal(map.get(KEY), 'broken'); assert.equal(store.notice, 'saved-unreadable');
  assert.equal(store.commit(sample, true), true); assert.equal(store.recoveryMode, false);
});
test('browser store: a commit that did not persist leaves the plan unsaved until one does', () => {
  const map = storage({[KEY]: 'broken'}); const store = new PlanStore(sample);
  assert.equal(store.unsaved, false);
  store.commit(sample); assert.equal(store.unsaved, true); assert.equal(map.get(KEY), 'broken');
  store.commit(sample, true); assert.equal(store.unsaved, false);
  const setItem = localStorage.setItem; localStorage.setItem = () => { throw new Error('Quota exceeded'); };
  store.commit(sample); assert.equal(store.unsaved, true);
  localStorage.setItem = setItem; store.reload(); assert.equal(store.unsaved, false);
});
test('browser store: a plan saved in another tab does not replace a change whose write failed here', () => {
  const map = storage(); const store = new PlanStore(sample); const setItem = localStorage.setItem;
  localStorage.setItem = () => { throw new Error('Quota exceeded'); };
  const mine = structuredClone(sample); mine.cats[0].extraKcal = 15; store.commit(mine);
  assert.equal(store.unsaved, true); assert.equal(store.notice, 'save-failed'); localStorage.setItem = setItem;
  const other = structuredClone(sample); other.cats[0].name = 'Renamed elsewhere'; map.set(KEY, JSON.stringify(other));
  assert.equal(store.external(KEY, JSON.stringify(other), false), 'conflict');
  assert.equal(store.unsaved, true); assert.equal(store.notice, 'save-conflict'); assert.equal(store.plan.cats[0].extraKcal, 15);
  assert.equal(store.commit(store.plan), true); assert.equal(JSON.parse(map.get(KEY)).cats[0].extraKcal, 15);
  assert.equal(store.unsaved, false); assert.equal(store.notice, '');
});
test('browser store: a change kept in memory because storage held unreadable data survives the next readable save elsewhere', () => {
  const map = storage({[KEY]: JSON.stringify(sample)}); const store = new PlanStore(sample);
  map.set(KEY, '{broken'); // written by another tab; the event never arrived
  const mine = structuredClone(sample); mine.cats[0].name = 'Mine';
  assert.equal(store.commit(mine), false); assert.equal(store.notice, 'external-unreadable'); assert.equal(store.unsaved, true);
  assert.equal(map.get(KEY), '{broken');
  const other = structuredClone(sample); other.cats[0].name = 'Other'; map.set(KEY, JSON.stringify(other));
  assert.equal(store.external(KEY, JSON.stringify(other), false), 'conflict');
  assert.equal(store.plan.cats[0].name, 'Mine'); assert.equal(store.notice, 'save-conflict'); assert.equal(store.recoveryMode, false);
  assert.equal(store.commit(store.plan), true); assert.equal(JSON.parse(map.get(KEY)).cats[0].name, 'Mine');
});
test('browser store: changes made on the sample in recovery mode are not replaced by another tab’s save', () => {
  const map = storage({[KEY]: 'broken'}); const store = new PlanStore(sample);
  const mine = structuredClone(sample); mine.cats[0].name = 'Mine';
  assert.equal(store.commit(mine), false); assert.equal(store.unsaved, true);
  const other = structuredClone(sample); other.cats[0].name = 'Other'; map.set(KEY, JSON.stringify(other));
  assert.equal(store.external(KEY, JSON.stringify(other), false), 'conflict');
  assert.equal(store.plan.cats[0].name, 'Mine'); assert.equal(store.notice, 'save-conflict');
  assert.equal(store.discardEdits(true), true); assert.equal(store.plan.cats[0].name, 'Other');
});
test('browser store: when another tab stores exactly the refused change, nothing is unsaved any more', () => {
  const map = storage({[KEY]: JSON.stringify(sample)}); const store = new PlanStore(sample);
  const other = structuredClone(sample); other.cats[0].name = 'B1'; map.set(KEY, JSON.stringify(other)); // missed event
  const mine = structuredClone(sample); mine.cats[0].name = 'Same in both';
  assert.equal(store.commit(mine), false); assert.equal(store.notice, 'save-conflict');
  const same = JSON.stringify(store.plan); map.set(KEY, same);
  assert.equal(store.external(KEY, same, false), 'reloaded', 'the page is drawn again without the notice');
  assert.equal(store.unsaved, false); assert.equal(store.notice, ''); assert.equal(store.plan.cats[0].name, 'Same in both');
  // From here on the other tab's saves are picked up again.
  other.cats[0].name = 'B2'; map.set(KEY, JSON.stringify(other));
  assert.equal(store.external(KEY, JSON.stringify(other), false), 'reloaded'); assert.equal(store.plan.cats[0].name, 'B2');
});
test('browser store: the same plan stored elsewhere also ends recovery mode with a kept change, and clears only the notice beside a dirty form', () => {
  const map = storage({[KEY]: 'broken'}); const store = new PlanStore(sample);
  const mine = structuredClone(sample); mine.cats[0].name = 'Mine';
  assert.equal(store.commit(mine), false); assert.equal(store.unsaved, true);
  const same = JSON.stringify(store.plan); map.set(KEY, same);
  assert.equal(store.storageEvent(KEY, true), 'cleared', 'a dirty form is not drawn again');
  assert.equal(store.unsaved, false); assert.equal(store.notice, ''); assert.equal(store.recoveryMode, false);
  assert.equal(store.plan.cats[0].name, 'Mine');
  // A save that finds exactly its own plan in storage (the missed-event path) counts as saved.
  const other = structuredClone(mine); other.cats[0].name = 'Both tabs'; map.set(KEY, JSON.stringify(other));
  assert.equal(store.commit(other), true); assert.equal(store.unsaved, false); assert.equal(store.notice, '');
  assert.equal(store.commit(other), true, 'and later saves go through');
});
test('browser store: a discard that cannot read storage keeps the plan in memory and says so', () => {
  storage({[KEY]: JSON.stringify(sample)}); const store = new PlanStore(sample);
  Object.defineProperty(globalThis, 'localStorage', { configurable: true, get() { throw new Error('Denied'); } });
  const mine = structuredClone(sample); mine.cats[0].name = 'Edited';
  assert.equal(store.commit(mine), false); assert.equal(store.unsaved, true);
  assert.equal(store.discardEdits(true), false); assert.equal(store.notice, 'storage-unavailable');
  assert.equal(store.plan.cats[0].name, 'Edited'); assert.equal(store.unsaved, true);
});
test('browser store: a storage event acts on what storage holds now, not on the value it carries', () => {
  const map = storage({[KEY]: JSON.stringify(sample)}); const store = new PlanStore(sample);
  // Another tab saves while this tab's reset waits behind its confirm dialog; the event is queued. Then the reset is written.
  const other = structuredClone(sample); other.cats[0].name = 'Saved in tab B'; map.set(KEY, JSON.stringify(other));
  const reset = structuredClone(sample); reset.name = 'After the reset';
  assert.equal(store.commit(reset, true), true);
  assert.equal(JSON.parse(map.get(`${KEY}.previous`)).cats[0].name, 'Saved in tab B');
  // The queued event arrives with tab B's older value: storage holds the reset, so nothing happens.
  assert.equal(store.storageEvent(KEY, false), 'ignored');
  assert.equal(store.plan.name, 'After the reset'); assert.equal(store.notice, '');
  assert.equal(store.commit(store.plan), true, 'the next save is not refused');
  // A real change elsewhere is picked up; other keys are not looked at; cleared storage (key null) keeps the plan in memory.
  other.cats[0].name = 'B again'; map.set(KEY, JSON.stringify(other));
  assert.equal(store.storageEvent('purrtion.locale', false), 'ignored'); assert.equal(store.plan.name, 'After the reset');
  assert.equal(store.storageEvent(KEY, false), 'reloaded'); assert.equal(store.plan.cats[0].name, 'B again');
  map.clear(); assert.equal(store.storageEvent(null, false), 'ignored'); assert.equal(store.plan.cats[0].name, 'B again');
});
test('browser store: commit returns false when storage is unavailable', () => {
  Object.defineProperty(globalThis, 'localStorage', {configurable: true, get() { throw new Error('Denied'); }});
  const store = new PlanStore(sample); assert.equal(store.commit(structuredClone(sample)), false);
});
test('browser store: reload after a conflict shows the other tab’s saved plan and clears the notice', () => {
  const map = storage(); const store = new PlanStore(sample);
  const other = structuredClone(sample); other.cats[0].name = 'Renamed elsewhere';
  map.set(KEY, JSON.stringify(other));
  assert.equal(store.external(KEY, JSON.stringify(other), true), 'conflict'); assert.equal(store.notice, 'external-conflict');
  store.reload();
  assert.equal(store.plan.cats[0].name, 'Renamed elsewhere'); assert.equal(store.notice, ''); assert.equal(store.recoveryMode, false);
});
test('browser store: reload with nothing saved gives the sample, and with the v1 key falls back like the constructor', () => {
  const map = storage(); const store = new PlanStore(sample);
  const next = structuredClone(sample); next.cats[0].extraKcal = 20; store.commit(next); map.delete(KEY);
  store.reload(); assert.deepEqual(store.plan, sample);
  const legacy = structuredClone(v1Sample); legacy.cats[0].name = 'Legacy name'; map.set(LEGACY_KEY, JSON.stringify(legacy));
  store.reload(); assert.equal(store.plan.cats[0].name, 'Legacy name'); assert.equal(store.plan.schemaVersion, 2);
});
test('browser store: reload of unreadable data enters recovery mode and is not overwritten', () => {
  const map = storage(); const store = new PlanStore(sample);
  map.set(KEY, 'broken'); store.reload();
  assert.equal(store.recoveryMode, true); assert.equal(store.damagedJSON(), 'broken'); assert.equal(store.notice, 'saved-unreadable');
  assert.equal(store.commit(sample), false); assert.equal(map.get(KEY), 'broken');
});
test('browser store: reload with unavailable storage keeps the in-memory plan and says so', () => {
  storage(); const store = new PlanStore(sample); const next = structuredClone(sample); next.cats[0].extraKcal = 20; store.commit(next);
  Object.defineProperty(globalThis, 'localStorage', {configurable: true, get() { throw new Error('Denied'); }});
  store.reload(); assert.equal(store.plan.cats[0].extraKcal, 20); assert.equal(store.notice, 'storage-unavailable');
});
test('browser store: discardEdits after a conflict shows the other tab’s plan; without a conflict it keeps memory', () => {
  const map = storage(); const store = new PlanStore(sample);
  assert.equal(store.discardEdits(), false); assert.deepEqual(store.plan, sample);
  const other = structuredClone(sample); other.cats[0].name = 'Renamed elsewhere';
  map.set(KEY, JSON.stringify(other));
  assert.equal(store.external(KEY, JSON.stringify(other), true), 'conflict');
  assert.equal(store.discardEdits(), true);
  assert.equal(store.plan.cats[0].name, 'Renamed elsewhere'); assert.equal(store.notice, '');
});
test('browser store: replacing a readable saved plan keeps it in .previous; a plain commit keeps nothing', () => {
  const old = JSON.stringify(sample); const map = storage({ [KEY]: old }); const store = new PlanStore(sample);
  const next = structuredClone(sample); next.cats[0].extraKcal = 20;
  store.commit(next); assert.equal(map.has(`${KEY}.previous`), false); assert.equal(store.backupJSON('previous'), null);
  const saved = map.get(KEY); store.commit(sample, true);
  assert.equal(map.get(`${KEY}.previous`), saved); assert.equal(store.backupJSON('previous'), saved); assert.equal(map.has(`${KEY}.recovery`), false);
});
test('browser store: later imports never erase the kept copy of unreadable data', () => {
  const map = storage({[KEY]: 'broken'}); const store = new PlanStore(sample);
  const first = structuredClone(sample); first.cats[0].extraKcal = 20;
  store.commit(first, true); assert.equal(map.get(`${KEY}.recovery`), 'broken');
  const firstSaved = map.get(KEY); store.commit(sample, true);
  assert.equal(store.backupJSON('recovery'), 'broken'); assert.equal(store.backupJSON('previous'), firstSaved);
});
test('browser store: reset to the sample, then an import, still keeps the real plan in .previous', () => {
  const real = structuredClone(sample); real.cats[0].name = 'My real cat';
  const map = storage({ [KEY]: JSON.stringify(real) }); const store = new PlanStore(sample);
  store.commit(sample, true); // reset
  const imported = structuredClone(sample); imported.cats[0].name = 'Imported';
  store.commit(imported, true);
  assert.equal(JSON.parse(map.get(`${KEY}.previous`)).cats[0].name, 'My real cat');
});
test('browser store: importing the same file twice keeps the real plan in .previous', () => {
  const real = structuredClone(sample); real.cats[0].name = 'My real cat';
  const map = storage({ [KEY]: JSON.stringify(real) }); const store = new PlanStore(sample);
  const file = structuredClone(sample); file.cats[0].name = 'Imported file';
  store.commit(file, true); store.commit(structuredClone(file), true);
  assert.equal(JSON.parse(map.get(`${KEY}.previous`)).cats[0].name, 'My real cat');
});
test('browser store: with a clock, the sample is dated relative to today on a first visit and on reset', () => {
  const dates = plan => plan.cats.flatMap(c => [c.profile.birthDate, ...c.weightLog.map(e => e.date)]);
  let today = '2026-10-09';
  const map = storage(); const store = new PlanStore(sample, () => today);
  assert.deepEqual(store.plan, sample, 'on the day the sample was written for, nothing moves');
  today = '2026-12-15'; // 67 days later
  assert.deepEqual(dates(new PlanStore(sample, () => today).plan), dates(sample).map(d => new Date(Date.parse(d) + 67 * 86400000).toISOString().slice(0, 10)));
  assert.equal(map.size, 0, 'still nothing saved');
  store.commit(store.sample, true); // "Reset to the sample plan"
  assert.equal(JSON.parse(map.get(KEY)).cats[1].weightLog.at(-1).date, '2026-12-15', "the last weigh-in is today's");
});
test('browser store: a sample saved on an earlier day is still recognised as the untouched sample', () => {
  let today = '2026-12-15';
  const real = structuredClone(sample); real.cats[0].name = 'My real cat';
  const map = storage({ [KEY]: JSON.stringify(real) });
  new PlanStore(sample, () => today).commit(new PlanStore(sample, () => today).sample, true); // reset on 15 December
  today = '2026-12-18';
  const store = new PlanStore(sample, () => today); // three days later the sample has other dates than the saved one
  const imported = structuredClone(sample); imported.cats[0].name = 'Imported';
  store.commit(imported, true);
  assert.equal(JSON.parse(map.get(`${KEY}.previous`)).cats[0].name, 'My real cat', 'the old sample did not push out the real plan');
});
test('browser store: another tab saving the sample ends recovery mode here too', () => {
  storage({ [KEY]: 'broken' }); const store = new PlanStore(sample);
  assert.equal(store.recoveryMode, true);
  // The plan in memory is the sample already, but the readable save elsewhere replaced the damaged data.
  assert.equal(store.external(KEY, JSON.stringify(sample), false), 'reloaded');
  assert.equal(store.recoveryMode, false); assert.equal(store.notice, '');
});
test('browser store: a save after a missed storage event raises the conflict first, then overwrites knowingly', () => {
  const map = storage({[KEY]: JSON.stringify(sample)}); const store = new PlanStore(sample);
  const other = structuredClone(sample); other.cats[0].name = 'Saved in another tab';
  map.set(KEY, JSON.stringify(other)); // no external() call: the event never arrived (e.g. page restored from the back/forward cache)
  const mine = structuredClone(sample); mine.cats[0].name = 'Mine';
  assert.equal(store.commit(mine), false);
  assert.equal(store.notice, 'save-conflict'); assert.equal(JSON.parse(map.get(KEY)).cats[0].name, 'Saved in another tab');
  assert.equal(store.plan.cats[0].name, 'Mine'); assert.equal(store.unsaved, true);
  // Leaving a clean page discards nothing: the change that was just refused (e.g. a new cat) stays until it is saved.
  assert.equal(store.discardEdits(), false); assert.equal(store.plan.cats[0].name, 'Mine');
  assert.equal(store.commit(mine), true);
  assert.equal(JSON.parse(map.get(KEY)).cats[0].name, 'Mine'); assert.equal(store.notice, '');
});
test('browser store: a refused save survives further saves in the other tab until it is saved or discarded', () => {
  const map = storage({[KEY]: JSON.stringify(sample)}); const store = new PlanStore(sample);
  const other = structuredClone(sample); other.cats[0].name = 'B1'; map.set(KEY, JSON.stringify(other)); // missed event
  const mine = structuredClone(sample); mine.cats.push({ ...structuredClone(sample.cats[0]), id: 'new-cat', name: 'New cat' });
  assert.equal(store.commit(mine), false); assert.equal(store.notice, 'save-conflict');
  // The form that held the change is clean again (dirty false). The other tab saves once more, and this page comes back from the cache.
  other.cats[0].name = 'B2'; map.set(KEY, JSON.stringify(other));
  assert.equal(store.external(KEY, JSON.stringify(other), false), 'conflict');
  other.cats[0].name = 'B3'; map.set(KEY, JSON.stringify(other));
  assert.equal(store.checkMissed(false), 'conflict');
  assert.equal(store.notice, 'save-conflict'); assert.equal(store.unsaved, true);
  assert.equal(store.plan.cats.length, sample.cats.length + 1, 'the refused change is still in memory');
  // Unreadable data written elsewhere, then a readable plan again: the notice changes in between, the refused change stays.
  map.set(KEY, '{broken'); assert.equal(store.external(KEY, '{broken', false), 'unreadable'); assert.equal(store.notice, 'external-unreadable');
  other.cats[0].name = 'B4'; map.set(KEY, JSON.stringify(other));
  assert.equal(store.external(KEY, JSON.stringify(other), false), 'conflict'); assert.equal(store.notice, 'save-conflict');
  assert.equal(store.plan.cats.length, sample.cats.length + 1);
  // A write that fails here does not release it either.
  const setItem = localStorage.setItem; localStorage.setItem = () => { throw new Error('Quota exceeded'); };
  assert.equal(store.commit(store.plan), false); assert.equal(store.notice, 'save-failed'); localStorage.setItem = setItem;
  other.cats[0].name = 'B5'; map.set(KEY, JSON.stringify(other));
  assert.equal(store.external(KEY, JSON.stringify(other), false), 'conflict');
  assert.equal(store.plan.cats.length, sample.cats.length + 1);
  // The next save overwrites knowingly, as the notice says; after it, other tabs' saves are picked up again.
  assert.equal(store.commit(store.plan), true);
  assert.equal(JSON.parse(map.get(KEY)).cats.at(-1).name, 'New cat'); assert.equal(store.notice, '');
  other.cats[0].name = 'B6'; assert.equal(store.external(KEY, JSON.stringify(other), false), 'reloaded');
  assert.equal(store.plan.cats.length, sample.cats.length);
});
test('browser store: a plan saved by an older build with characters that are no longer accepted still opens', () => {
  // Until 2026-12-15 the validator let U+2028, U+2029 and C1 controls through; a pasted note could hold one.
  const old = structuredClone(sample); old.cats[0].name = 'My cat'; old.foods[0].note = 'Line one\u2028Line two\u0085';
  const map = storage({[KEY]: JSON.stringify(old)}); const store = new PlanStore(sample);
  assert.equal(store.recoveryMode, false); assert.equal(store.notice, '');
  assert.equal(store.plan.cats[0].name, 'My cat'); assert.equal(store.plan.foods[0].note, 'Line one\nLine two');
  assert.equal(store.commit(store.plan), true); assert.equal(JSON.parse(map.get(KEY)).foods[0].note, 'Line one\nLine two');
});
test('browser store: a failed write is not mistaken for another tab\'s save on the next commit', () => {
  const map = storage({[KEY]: JSON.stringify(sample)}); const store = new PlanStore(sample);
  const set = localStorage.setItem; localStorage.setItem = () => { throw new Error('quota'); };
  const next = structuredClone(sample); next.cats[0].name = 'Retry';
  assert.equal(store.commit(next), false); assert.equal(store.notice, 'save-failed');
  localStorage.setItem = set;
  assert.equal(store.commit(next), true); assert.equal(JSON.parse(map.get(KEY)).cats[0].name, 'Retry');
});
test('browser store: in recovery mode, a readable save from another tab during unsaved edits ends recovery, so Save overwrites it knowingly', () => {
  const map = storage({[KEY]: 'broken'}); const store = new PlanStore(sample);
  assert.equal(store.recoveryMode, true);
  const other = structuredClone(sample); other.cats[0].name = 'Other'; const otherText = JSON.stringify(other); map.set(KEY, otherText);
  assert.equal(store.external(KEY, otherText, true), 'conflict'); assert.equal(store.notice, 'external-conflict');
  const mine = structuredClone(sample); mine.cats[0].name = 'Mine';
  assert.equal(store.commit(mine), true); assert.equal(JSON.parse(map.get(KEY)).cats[0].name, 'Mine');
});
test('browser store: an explicit discard after a refused save shows the other tab’s plan; leaving the page does not', () => {
  const map = storage({[KEY]: JSON.stringify(sample)}); const store = new PlanStore(sample);
  const other = structuredClone(sample); other.cats[0].name = 'Saved in another tab'; map.set(KEY, JSON.stringify(other));
  const mine = structuredClone(sample); mine.cats[0].name = 'Mine';
  assert.equal(store.commit(mine), false); assert.equal(store.notice, 'save-conflict');
  assert.equal(store.discardEdits(), false); assert.equal(store.plan.cats[0].name, 'Mine');
  assert.equal(store.discardEdits(true), true);
  assert.equal(store.plan.cats[0].name, 'Saved in another tab'); assert.equal(store.notice, ''); assert.equal(store.unsaved, false);
});
test('browser store: checkMissed (a page restored from the back/forward cache) acts on a save it never saw, and only then', () => {
  const map = storage({[KEY]: JSON.stringify(sample)}); const store = new PlanStore(sample);
  assert.equal(store.checkMissed(false), 'ignored', 'storage holds what this tab last saw');
  const other = structuredClone(sample); other.cats[0].name = 'Saved in another tab'; map.set(KEY, JSON.stringify(other));
  assert.equal(store.checkMissed(false), 'reloaded'); assert.equal(store.plan.cats[0].name, 'Saved in another tab');
  assert.equal(store.checkMissed(false), 'ignored', 'seen now');
  const again = structuredClone(sample); again.cats[0].name = 'Saved again'; map.set(KEY, JSON.stringify(again));
  assert.equal(store.checkMissed(true), 'conflict'); assert.equal(store.notice, 'external-conflict'); assert.equal(store.plan.cats[0].name, 'Saved in another tab');
  map.set(KEY, 'broken'); assert.equal(store.checkMissed(false), 'unreadable');
  Object.defineProperty(globalThis, 'localStorage', { configurable: true, get() { throw new Error('Denied'); } });
  assert.equal(store.checkMissed(false), 'ignored', 'unavailable storage');
});
test('browser store: an import in recovery mode backs up the readable plan another tab stored meanwhile', () => {
  const map = storage({[KEY]: 'broken'}); const store = new PlanStore(sample);
  const other = structuredClone(sample); other.name = 'Saved in the other tab';
  map.set(KEY, JSON.stringify(other)); // the storage event is still queued behind the confirm dialog
  const imported = structuredClone(sample); imported.name = 'Imported';
  assert.equal(store.commit(imported, true), true);
  assert.equal(JSON.parse(map.get(KEY + '.previous')).name, 'Saved in the other tab');
  assert.equal(map.has(KEY + '.recovery'), false);
});
test('browser store: unreadable text another tab stored meanwhile goes to .recovery, not over the previous plan', () => {
  const mine = structuredClone(sample); mine.name = 'Mine';
  const map = storage({[KEY]: JSON.stringify(mine), [KEY + '.previous']: 'the plan before mine'}); const store = new PlanStore(sample);
  map.set(KEY, 'written by a newer build');
  const imported = structuredClone(sample); imported.name = 'Imported';
  assert.equal(store.commit(imported, true), true);
  assert.equal(map.get(KEY + '.recovery'), 'written by a newer build');
  assert.equal(map.get(KEY + '.previous'), 'the plan before mine');
});
test('browser store: an import whose write fails leaves the earlier backup as it was', () => {
  const mine = structuredClone(sample); mine.name = 'Mine';
  const map = storage({[KEY]: JSON.stringify(mine), [KEY + '.previous']: 'the plan before mine'}); const store = new PlanStore(sample);
  const setItem = globalThis.localStorage.setItem;
  globalThis.localStorage.setItem = (key, value) => { if (key === KEY) throw new Error('Quota'); setItem(key, value); };
  const imported = structuredClone(sample); imported.name = 'Imported';
  assert.equal(store.commit(imported, true), false); assert.equal(store.notice, 'save-failed');
  assert.equal(JSON.parse(map.get(KEY)).name, 'Mine');
  assert.equal(map.get(KEY + '.previous'), 'the plan before mine');
  // With no earlier backup, the copy made for the failed import goes again.
  map.delete(KEY + '.previous');
  assert.equal(store.commit(imported, true), false); assert.equal(map.has(KEY + '.previous'), false);
});
test('browser store: recovery mode ends when the unreadable data is removed from storage, and nothing is written back', () => {
  const map = storage({[KEY]: 'broken'}); const store = new PlanStore(sample);
  map.delete(KEY);
  assert.equal(store.storageEvent(KEY, false), 'cleared');
  assert.equal(store.recoveryMode, false); assert.equal(store.notice, ''); assert.equal(store.damagedJSON(), null); assert.equal(map.size, 0);
  const next = structuredClone(sample); next.cats[0].extraKcal = 20;
  assert.equal(store.commit(next), true); assert.equal(JSON.parse(map.get(KEY)).cats[0].extraKcal, 20);
});
test('browser store: a change made in recovery mode stays flagged when the unreadable data is removed', () => {
  const map = storage({[KEY]: 'broken'}); const store = new PlanStore(sample);
  const next = structuredClone(sample); next.cats[0].extraKcal = 20;
  assert.equal(store.commit(next), false);
  map.delete(KEY);
  assert.equal(store.storageEvent(null, true), 'cleared');
  assert.equal(store.unsaved, true); assert.equal(store.notice, 'save-failed'); assert.equal(store.plan.cats[0].extraKcal, 20);
  assert.equal(store.commit(store.plan), true); assert.equal(store.unsaved, false); assert.equal(store.notice, '');
});
