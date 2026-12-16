import test from 'node:test';
import assert from 'node:assert/strict';
import { decimal, decimalPattern, dateValue, wholeKcal, newId, errorText, full } from '../../../dist/web/apps/web/src/dom.js';
import { detectLocale, translate, ui, setLocale, num, signed } from '../../../dist/web/apps/web/src/i18n.js';
import { parsePlanJSON, parsePlan, calculatePlan } from '../../../dist/web/packages/core/src/index.js';
import { allowedGoals, goalReasonKey } from '../../../dist/web/apps/web/src/wizard.js';
import { idealWeightToStore } from '../../../dist/web/apps/web/src/estimate.js';
import { buildInfo, reportUrl } from '../../../dist/web/apps/web/src/build-info.js';
import { execFileSync } from 'node:child_process';
import { readFileSync } from 'node:fs';

test('decimal: accepts point or comma, leading and trailing separators', () => {
  setLocale('en');
  for (const [text, value] of [['5', 5], ['4.5', 4.5], ['4,5', 4.5], ['.5', 0.5], [',5', 0.5], ['5.', 5], ['5,', 5], [' 6 ', 6], ['0', 0]])
    assert.equal(decimal(text, 'Weight', 3), value, text);
});
test('decimal: rejects grouping, signs, exponents, blanks and non-finite values', () => {
  setLocale('en');
  for (const text of ['', ' ', '.', ',', '1.000,5', '1,000.5', '1 000', '-1', '+1', '1e3', 'Infinity', 'NaN', '5..', '0x10', '9'.repeat(400)])
    assert.throws(() => decimal(text, 'Weight', 3), /Weight/, text);
});
test('decimal: rejects more decimals than the field allows, so grouped input is not read as a fraction', () => {
  setLocale('en');
  assert.throws(() => decimal('1,200', 'Target', 1), /Target.*thousands separators.*decimal places allowed: 1/);
  assert.throws(() => decimal('1.200', 'Target', 1), /Target/);
  assert.throws(() => decimal('2,55', 'Grams', 1), /Grams/);
  assert.throws(() => decimal('4,1255', 'Weight', 3), /Weight/);
  assert.throws(() => decimal('5.5', 'Months', 0), /Months/);
  assert.equal(decimal('4,125', 'Weight', 3), 4.125);
  assert.equal(decimal('1200,5', 'Target', 1), 1200.5);
  assert.equal(decimal('.25', 'Share', 2), 0.25);
  assert.equal(decimal('5.', 'Months', 0), 5);
  assert.equal(decimal('7', 'Months', 0), 7);
});
test('decimal pattern: matches the same inputs as decimal() for the field limit', () => {
  const matches = (limit, text) => new RegExp(`^${decimalPattern(limit)}$`, 'v').test(text);
  for (const [limit, text, ok] of [[1, '1200', true], [1, '1200,5', true], [1, '1,200', false], [3, '4,125', true], [3, '4,1255', false],
    [2, '.25', true], [2, '.255', false], [2, '5.', true], [1, '.', false], [0, '12', true], [0, '1.5', false],
    // decimal() trims, so the browser's own check must not refuse a pasted value with spaces around it
    [3, ' 4.5', true], [3, '4.5 ', true], [0, ' 12 ', true], [3, '4 5', false], [3, ' ', false]])
    assert.equal(matches(limit, text), ok, `${limit} ${text}`);
});
test('locale detection: saved preference, then a German browser language, else English', () => {
  assert.equal(detectLocale('de', 'en-US'), 'de');
  assert.equal(detectLocale('en', 'de-DE'), 'en');
  assert.equal(detectLocale(null, 'de-AT'), 'de');
  assert.equal(detectLocale(null, 'DE'), 'de');
  assert.equal(detectLocale(undefined, 'fr-FR'), 'en');
  assert.equal(detectLocale('xx', null), 'en');
});
test('i18n: German and English tables have the same keys, no empty texts, and fill placeholders', () => {
  assert.deepEqual(Object.keys(ui.de).sort(), Object.keys(ui.en).sort());
  for (const locale of ['en', 'de']) for (const [key, text] of Object.entries(ui[locale])) assert.ok(text.trim(), `${locale} ${key}`);
  for (const [key, text] of Object.entries(ui.en)) {
    const names = text.match(/\{\w+\}/g)?.sort() ?? [];
    assert.deepEqual(ui.de[key].match(/\{\w+\}/g)?.sort() ?? [], names, `placeholders of ${key}`);
  }
  assert.equal(translate('de', 'wizard.progress', { n: '2', total: '9' }), 'Schritt 2 von 9');
});
test('build info: the built site names the package version, the git commit it was built from, and where to report bugs', () => {
  const pkg = JSON.parse(readFileSync(new URL('../../../package.json', import.meta.url), 'utf8'));
  assert.equal(buildInfo.version, pkg.version);
  let head = null;
  try { head = execFileSync('git', ['rev-parse', '--short=7', 'HEAD'], { encoding: 'utf8', stdio: ['ignore', 'pipe', 'ignore'] }).trim(); } catch { /* not a git checkout */ }
  if (head) assert.match(buildInfo.build, new RegExp(`^${head}(-dirty)?$`));
  else assert.equal(buildInfo.build, 'unknown');
  assert.match(reportUrl, /^https:\/\/github\.com\/[\w.-]+\/[\w.-]+\/issues$/);
});
test('wholeKcal rounds to the printed figure and is raised only to stay at or above the floor', () => {
  assert.equal(wholeKcal(145.31, 136.2), 145, 'nearest, the figure printed next to it');
  assert.equal(wholeKcal(136.2, 136.2), 137, 'nearest would fall below the floor');
  assert.equal(wholeKcal(140.435, 140.435), 141);
  assert.equal(wholeKcal(189.5), 190); assert.equal(wholeKcal(189.4), 189, 'no floor: plain nearest');
  assert.equal(wholeKcal(189.4, null), 189);
  assert.equal(wholeKcal(0.2), 1); assert.equal(wholeKcal(5000, 100), 3000, 'clamped to the limits');
});
test('wholeKcal keeps a target taken from an estimate at or above the floor', () => {
  const plan = parsePlanJSON(readFileSync(new URL('../../../shared/default-plan.json', import.meta.url), 'utf8'));
  Object.assign(plan.cats[0], { weightKg: 6, goal: 'loss', targetSource: 'owner', profile: { ...plan.cats[0].profile, birthDate: '2020-01-01', approxAgeYears: null, neutered: 'yes',
    bcs: 7, mcs: 'normal', medical: [], endOfLife: false, idealWeightKg: 5, idealWeightSource: 'veterinarian', verifiedIntakeKcal: 150 } });
  const run = () => calculatePlan(plan, { asOf: '2026-11-02' }).cats[0];
  const { estimate } = run();
  assert.equal(estimate.startKcal, estimate.floorKcal); assert.ok(Math.abs(estimate.startKcal - 140.435) < 0.01);
  plan.cats[0].targetKcal = wholeKcal(estimate.startKcal, estimate.floorKcal);
  assert.equal(plan.cats[0].targetKcal, 141); assert.equal(run().estimate.comparison.belowFloor, false);
});
test('num prints values that round to zero as 0, not -0', () => {
  setLocale('en');
  assert.equal(num(-0.004, 2), '0'); assert.equal(num(-0.006, 2), '-0.01');
});
test('newId works without crypto.randomUUID, which exists only on HTTPS and localhost', () => {
  const own = Object.getOwnPropertyDescriptor(crypto, 'randomUUID');
  Object.defineProperty(crypto, 'randomUUID', { value: undefined, configurable: true });
  try {
    const a = newId('cat'), b = newId('cat');
    assert.match(a, /^cat-[0-9a-f]{32}$/); assert.notEqual(a, b);
  } finally { if (own) Object.defineProperty(crypto, 'randomUUID', own); else delete crypto.randomUUID; }
  assert.match(newId('cat'), /^cat-[0-9a-f-]{36}$/);
});
test('wizard goals: loss only from BCS 6 up, gain only at BCS 4, kittens, reproduction and an unknown BCS stay on maintain', () => {
  const asOf = '2026-10-09';
  const adult = { ageMode: 'birth', birthDate: '2020-01-01', years: '', months: '', sex: 'female', neutered: 'yes', repro: 'none', bcs: '5' };
  const goals = o => allowedGoals({ ...adult, ...o }, asOf);
  assert.deepEqual(goals({}), ['maintain']);
  assert.deepEqual(goals({ bcs: '6' }), ['loss', 'maintain']); assert.deepEqual(goals({ bcs: '9' }), ['loss', 'maintain']);
  assert.deepEqual(goals({ bcs: '4' }), ['gain', 'maintain']);
  assert.deepEqual(goals({ bcs: '' }), ['maintain']);
  assert.deepEqual(goals({ bcs: '8', birthDate: '2026-06-01' }), ['maintain'], 'kitten');
  assert.deepEqual(goals({ bcs: '8', ageMode: 'approx', years: '', months: '4' }), ['maintain'], 'kitten by approximate age');
  assert.deepEqual(goals({ bcs: '8', neutered: 'no', repro: 'gestation' }), ['maintain'], 'reproduction');
  assert.deepEqual(goals({ bcs: '8', sex: 'male', neutered: 'no', repro: 'gestation' }), ['loss', 'maintain'], 'a male answer of a skipped step is ignored');
});

test('wizard: a birth date the engine would refuse gives no age instead of an error on every step change', () => {
  const asOf = '2026-10-09';
  // What a date field holds while its year is typed over ("20" so far), and a five-digit year.
  for (const birthDate of ['0020-05-01', '12026-05-01']) {
    const answers = { ageMode: 'birth', birthDate, years: '', months: '', sex: 'female', neutered: 'yes', repro: 'none', bcs: '8' };
    assert.deepEqual(allowedGoals(answers, asOf), ['loss', 'maintain'], birthDate);
    assert.equal(goalReasonKey(answers, asOf), 'wizard.goal.over', birthDate);
  }
});
test('dateValue: a date field value outside the engine\'s years is refused in the user\'s language', () => {
  setLocale('de');
  assert.throws(() => dateValue('0020-05-01', 'Geburtsdatum'), /^Error: Geburtsdatum: Geben Sie ein vollständiges Datum/);
  assert.throws(() => dateValue('12026-05-01', 'Geburtsdatum'), /vierstelliger Jahreszahl/);
  setLocale('en');
  assert.throws(() => dateValue('2026-02-30', 'Date of birth'), /^Error: Date of birth: enter a complete date/);
  assert.equal(dateValue('2026-02-28', 'Date of birth'), '2026-02-28');
});
test('wizard goal step: the caption names the actual reason, and a score of 1 to 3 is not called ideal', () => {
  const asOf = '2026-10-09';
  const base = { sex: 'female', neutered: 'yes', ageMode: 'approx', years: '5', months: '', birthDate: '', repro: 'none', bcs: '5' };
  const key = answers => goalReasonKey({ ...base, ...answers }, asOf);
  for (const bcs of ['1', '2', '3']) assert.equal(key({ bcs }), 'wizard.goal.low', bcs);
  assert.equal(key({ bcs: '4' }), 'wizard.goal.under'); assert.equal(key({ bcs: '5' }), 'wizard.goal.ideal');
  for (const bcs of ['6', '7', '8', '9']) assert.equal(key({ bcs }), 'wizard.goal.over', bcs);
  assert.equal(key({ bcs: '' }), 'wizard.goal.noBcs');
  assert.equal(key({ years: '0', months: '6', bcs: '7' }), 'wizard.goal.kitten');
  assert.equal(key({ neutered: 'no', repro: 'lactation', bcs: '7' }), 'wizard.goal.repro');
  assert.equal(key({ neutered: 'yes', repro: 'lactation', bcs: '7' }), 'wizard.goal.over', 'a neutered cat is not asked about nursing');
  for (const locale of ['en', 'de']) for (const name of ['low', 'ideal', 'over', 'under', 'noBcs', 'kitten', 'repro'])
    assert.ok(ui[locale][`wizard.goal.${name}`], `${locale} ${name}`);
  assert.doesNotMatch(ui.en['wizard.goal.low'], /ideal/i);
});
test('idealWeightToStore: the ideal weight that is stored when a weight-loss estimate is adopted (ENGINE.md D3), and why', () => {
  const plan = parsePlanJSON(readFileSync(new URL('../../../shared/default-plan.json', import.meta.url), 'utf8'));
  const cat = { ...plan.cats[0], goal: 'loss', weightKg: 5, weightLog: [],
    profile: { ...plan.cats[0].profile, bcs: 7, idealWeightKg: null, idealWeightSource: null, medical: [], endOfLife: false, verifiedIntakeKcal: null } };
  const estimate = c => calculatePlan({ ...plan, cats: [c] }, { asOf: '2026-10-09' }).cats[0].estimate;
  const e = estimate(cat);
  assert.equal(e.equation, 'weight-loss-aaha'); assert.equal(e.idealWeight.source, 'bcs-estimate');
  const stored = idealWeightToStore(e);
  assert.equal(stored, Math.round(e.idealWeight.kg * 100) / 100); assert.ok(stored < 5);
  // Why it matters: with the stored ideal weight the plan can end. Without it the ideal weight moves down with every weigh-in.
  const log = [5.08, 5.04, 5.0].map((weightKg, i) => ({ id: `w${i}`, date: ['2026-09-11', '2026-09-25', '2026-10-09'][i], weightKg, bcs: null }));
  const reached = { ...cat, weightKg: 5, weightLog: log, profile: { ...cat.profile, idealWeightKg: 5, idealWeightSource: 'estimate' } };
  assert.equal(calculatePlan({ ...plan, cats: [reached] }, { asOf: '2026-10-09' }).cats[0].trend.suggestion.reason, 'ideal-weight-reached');
  assert.notEqual(calculatePlan({ ...plan, cats: [{ ...cat, weightLog: log }] }, { asOf: '2026-10-09' }).cats[0].trend.suggestion?.reason, 'ideal-weight-reached');
  // A veterinary ideal weight, or a maintenance plan, stores nothing.
  assert.equal(idealWeightToStore(estimate({ ...cat, profile: { ...cat.profile, idealWeightKg: 4.5, idealWeightSource: 'veterinarian' } })), null);
  assert.equal(idealWeightToStore(estimate({ ...cat, goal: 'maintain' })), null);
});
test('signed prints the direction of a change, and no sign for zero', () => {
  setLocale('en');
  assert.equal(signed(0.53, 2), '+0.53'); assert.equal(signed(-0.53, 2), '−0.53'); assert.equal(signed(0, 2), '0'); assert.equal(signed(-0.001, 1), '0');
  setLocale('de'); assert.equal(signed(-1.25, 2), '−1,25'); setLocale('en');
});
test('errorText: validation errors from the editors show a field label and a translated detail', () => {
  const plan = JSON.parse(readFileSync(new URL('../../../shared/default-plan.json', import.meta.url), 'utf8'));
  const catch_ = (edit) => { const copy = structuredClone(plan); edit(copy); try { parsePlan(copy); } catch (err) { return err; } assert.fail('should throw'); };
  setLocale('de');
  const de = errorText(catch_(p => { p.cats[0].targetKcal = 5000; }));
  assert.doesNotMatch(de, /cats\[/);
  assert.match(de, new RegExp(`^${ui.de['target.kcal']}: .*1.*3\\.000`));
  setLocale('en');
  const en = errorText(catch_(p => { p.activities[0].sharePercent = 0; }));
  assert.equal(en, `${ui.en['home.activities']}: ${ui.en['plan.shares']}`);
});
test('styles: form controls, the food note textarea included, inherit the page font', () => {
  const css = readFileSync(new URL('../styles.css', import.meta.url), 'utf8');
  const selectors = css.match(/^([^{}\n]+)\{\s*font:inherit;/m)?.[1].split(',').map(s => s.trim());
  for (const tag of ['button', 'input', 'select', 'textarea']) assert.ok(selectors?.includes(tag), tag);
});
test('full: an add button is disabled with a reason only at the list limit', () => {
  setLocale('en');
  const below = full({ disabled: false, title: '' }, 49, 50, 'cat.max');
  assert.deepEqual([below.disabled, below.title], [false, '']);
  const at = full({ disabled: false, title: '' }, 50, 50, 'cat.max');
  assert.deepEqual([at.disabled, at.title], [true, 'A plan holds at most 50 cats.']);
});
