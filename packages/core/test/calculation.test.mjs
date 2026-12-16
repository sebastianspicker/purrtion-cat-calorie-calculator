import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { calculatePlan, parsePlan, parsePlanJSON, roundToEditorPrecision, sampleAsOf, shiftPlanDates, isUntouchedSample, SAMPLE_AS_OF, daysBetween, planToJSON, planToCSV, kcalPerGram, energyInUnit, rer, allocateRounded, PlanError } from '../../../dist/web/packages/core/src/index.js';
const seed = JSON.parse(readFileSync(new URL('../../../shared/default-plan.json', import.meta.url), 'utf8'));
const v1Vectors = JSON.parse(readFileSync(new URL('./fixtures/golden-cases-v1.json', import.meta.url), 'utf8'));
const asOf = '2026-10-09', opts = { asOf };
const clone = () => structuredClone(seed);
const close = (actual, expected) => assert.ok(Math.abs(actual - expected) < 1e-8, `${actual} ≠ ${expected}`);
test('CALCULATIONS.md Luna example keeps full precision until final portion rounding', () => {
  const r = calculatePlan(seed, opts).cats[0];
  close(r.fixedKcal, 159.133294);
  close(r.balanceKcal, 30.866706);
  close(r.balanceGramsExact, 8.071643619);
  assert.equal(r.balanceGramsRounded, 8);
  close(r.roundedDailyKcal, 189.7260282256214);
  assert.deepEqual(r.activities.map(a => a.roundedGrams), [3, 2, 3]);
});
for (const vector of v1Vectors) test(`v1 golden migrates with identical allocation: ${vector.name}`, () => {
  const result = calculatePlan(vector.plan, opts);
  for (const expected of vector.expected.cats) {
    const actual = result.cats.find(cat => cat.id === expected.id);
    for (const [key, old] of [['fixedGrams', 'wetGrams'], ['fixedKcal', 'wetKcal'], ['balanceKcal', 'dryKcal'], ['balanceGramsExact', 'dryGramsExact'],
      ['balanceGramsRounded', 'dryGramsRounded'], ['overBudgetKcal', 'overBudgetKcal']]) close(actual[key], expected[old]);
    assert.deepEqual(actual.activities.map(a => a.roundedGrams), expected.activityRoundedGrams);
  }
  close(result.totals.balanceGramsExact, vector.expected.totalDryGramsExact);
  assert.equal(result.totals.balanceGramsRounded, vector.expected.totalDryGramsRounded);
});
test('regression: the example household portions on 2026-10-09', () => {
  const result = calculatePlan(seed, opts);
  assert.deepEqual(seed.cats.map(c => c.targetKcal), [190, 145, 266, 210, 231]);
  assert.deepEqual(result.cats.map(c => c.balanceGramsRounded), [8, 11, 59, 280, 160]);
  assert.deepEqual(result.cats.map(c => c.activities.map(a => a.roundedGrams)), [[3, 2, 3], [3, 3, 5], [18, 18, 23], [84, 84, 112], [48, 48, 64]]);
  assert.deepEqual(result.cats.map(c => c.fixedGrams), [170, 140, 40, 0, 0]);
  assert.equal(result.totals.balanceGramsRounded, 518);
  assert.deepEqual(result.totals.balanceByFood.map(b => [b.foodId, b.gramsRounded]), [['dry-adult', 19], ['dry-kitten', 59], ['wet-fish', 280], ['raw-mix', 160]]);
  assert.deepEqual(result.cats.map(c => [c.estimate.status, c.estimate.equation, Math.round(c.estimate.startKcal)]),
    [['ok', 'adult-fediaf', 190], ['ok', 'weight-loss-aaha', 145], ['ok', 'kitten-nrc', 266], ['reference-only', 'adult-fediaf', 183], ['ok', 'adult-fediaf', 231]]);
  assert.deepEqual(result.cats[1].trend.suggestion, { action: 'none', reason: 'on-track', suggestedKcal: null });
  assert.deepEqual(result.cats.map(c => c.nutrition.status === 'ok' ? [...c.nutrition.warnings, ...c.nutrition.notes] : c.nutrition.status),
    [[], ['protein-below-5g-per-kg-ibw'], [], ['ckd-protein-vet'], []]);
});
test('1600 kJ/100g uses exact 4.184 conversion, not rounded 3.824', () => close(kcalPerGram(seed.foods[2]), 1600 / 4.184 / 100));
test('conversion between all four label units preserves energy density', () => {
  for (const unit of ['kcal/100g', 'kJ/100g', 'kcal/kg', 'kJ/kg']) {
    close(kcalPerGram({ energyPerUnit: energyInUnit(seed.foods[2], unit), energyUnit: unit }), kcalPerGram(seed.foods[2]));
  }
});
test('goals and current weights never silently change chosen targets', () => {
  const p = clone(); p.cats[0].weightKg = 4; p.cats[0].goal = 'gain';
  close(calculatePlan(p, opts).cats[0].balanceGramsExact, calculatePlan(seed, opts).cats[0].balanceGramsExact);
});
test('unconfirmed source and completeness warnings are preserved', () => {
  assert.deepEqual(calculatePlan(seed, opts).cats.map(c => c.warnings), [['estimated-energy'], ['estimated-energy', 'provisional-target'],
    ['provisional-target'], [], ['estimated-energy', 'unknown-completeness']]);
});
test('balance-food warnings follow delivered grams after rounding', () => {
  for (const [target, fixed, grams, overTen] of [[190, 189.6, 0, false], [199, 179.4, 20, true], [194, 174.6, 19, false]]) {
    const p = clone(); p.cats = [p.cats[0]];
    const c = p.cats[0], complete = p.foods[0], balance = p.foods[2];
    Object.assign(complete, { energyPerUnit: 100, energyUnit: 'kcal/100g', energySource: 'label', completeness: 'complete', analysis: null });
    Object.assign(balance, { energyPerUnit: 100, energyUnit: 'kcal/100g', energySource: 'estimate', completeness: 'complementary', analysis: null });
    Object.assign(c, { targetKcal: target, extraKcal: 0, targetSource: 'owner', balanceFoodId: balance.id,
      meals: [{ id: 'fixed', label: 'Fixed meal', foodId: complete.id, grams: fixed }] });
    const r = calculatePlan(p, opts).cats[0];
    assert.equal(r.balanceGramsRounded, grams);
    assert.equal(r.warnings.includes('complementary-balance-food'), grams > 0);
    assert.equal(r.warnings.includes('estimated-energy'), grams > 0);
    assert.equal(r.warnings.includes('extras-over-10-percent'), overTen);
    balance.completeness = 'unknown';
    assert.equal(calculatePlan(p, opts).cats[0].warnings.includes('unknown-completeness'), grams > 0);
  }
});
test('confirmed complete foods and veterinarian target remove those warnings', () => {
  const p = clone();
  p.foods.forEach(f => { f.energyPerUnit ??= 100; f.energySource = 'label'; f.completeness = 'complete'; }); p.cats.forEach(c => { c.targetSource = 'veterinarian'; });
  assert.deepEqual(calculatePlan(p, opts).cats.map(c => c.warnings), [[], [], [], [], []]);
});
test('unused estimated foods do not taint a confirmed ration', () => {
  const p = clone(); p.cats[0].meals = [];
  assert.deepEqual(calculatePlan(p, opts).cats[0].warnings, []);
});
test('supplementary calories above 10% trigger a warning; exactly 10% does not', () => {
  const p = clone(); p.cats[0].extraKcal = 19;
  assert.ok(!calculatePlan(p, opts).cats[0].warnings.includes('extras-over-10-percent'));
  p.cats[0].extraKcal = 19.1; assert.ok(calculatePlan(p, opts).cats[0].warnings.includes('extras-over-10-percent'));
});
test('complementary balance food is flagged instead of treated as a complete ration', () => {
  const p = clone(); p.foods[2].completeness = 'complementary';
  assert.ok(calculatePlan(p, opts).cats[0].warnings.includes('complementary-balance-food'));
});
test('whole-gram household total sums rounded containers, not rounded household arithmetic', () => {
  const p = clone(); p.cats.forEach(c => { c.meals = []; c.targetKcal = 10; });
  const r = calculatePlan(p, opts);
  assert.deepEqual(r.cats.map(c => c.balanceGramsRounded), [3, 3, 3, 13, 7]);
  assert.equal(r.totals.balanceGramsRounded, 29); assert.equal(Math.round(r.totals.balanceGramsExact), 28);
});
test('allocation uses stable tie-breaks and preserves the rounded ration', () => {
  assert.deepEqual(allocateRounded(5, [{ id: 'a', label: 'A', sharePercent: 50 }, { id: 'b', label: 'B', sharePercent: 50 }]), [3, 2]);
  // 36.4, 204.2 and 9.4 g: the .4 fractions differ only by float noise, so activity order decides.
  assert.deepEqual(allocateRounded(250, [{ id: 'a', label: 'A', sharePercent: 14.56 }, { id: 'b', label: 'B', sharePercent: 81.68 }, { id: 'c', label: 'C', sharePercent: 3.76 }]), [37, 204, 9]);
});
test('roundToEditorPrecision rounds values to what the editors accept (same as Swift)', () => {
  const p = clone(); const c = p.cats[0];
  Object.assign(c, { weightKg: 4.12345, targetKcal: 189.9951, extraKcal: 0.0001 }); c.meals[0].grams = 85.126;
  c.profile.idealWeightKg = 4.0006; c.weightLog = [{ id: 'w1', date: '2026-01-01', weightKg: 4.2004, bcs: null }];
  p.foods[0].energyPerUnit = 93.60816;
  const r = roundToEditorPrecision(parsePlan(p)), rc = r.cats[0];
  assert.deepEqual([rc.weightKg, rc.targetKcal, rc.extraKcal, rc.meals[0].grams, rc.profile.idealWeightKg, rc.weightLog[0].weightKg, r.foods[0].energyPerUnit],
    [4.123, 190, 0, 85.13, 4.001, 4.2, 93.6082]);
  assert.ok(!Object.is(rc.extraKcal, -0) && planToJSON(r).includes('"extraKcal": 0,'));
  assert.deepEqual(roundToEditorPrecision(r), r, 'idempotent');
  assert.equal(parsePlan(p).cats[0].weightKg, 4.12345, 'the engine itself keeps exact values');
});
test('the example household looks the same on any day once its dates are moved to that day (same as Swift)', () => {
  const sample = parsePlan(clone());
  assert.deepEqual(sampleAsOf(sample, SAMPLE_AS_OF), sample);
  const reference = calculatePlan(sample, { asOf: SAMPLE_AS_OF });
  for (const today of ['2026-12-15', '2027-02-28', '2028-02-29', '2031-06-09', '2026-01-01']) {
    const moved = sampleAsOf(sample, today);
    assert.deepEqual(parsePlan(moved), moved, 'still a valid plan');
    assert.deepEqual(calculatePlan(moved, { asOf: today }), reference, today);
    assert.equal(moved.cats[1].weightLog.at(-1).date, today, 'the last weigh-in is from today');
    assert.ok(isUntouchedSample(moved, sample));
    assert.deepEqual(shiftPlanDates(moved, daysBetween(today, SAMPLE_AS_OF)), sample, 'moving back restores the file');
  }
  // Left alone, the file's household goes stale: that is what the shift prevents.
  assert.notDeepEqual(calculatePlan(sample, { asOf: '2026-12-15' }), reference);
  const renamed = sampleAsOf(sample, '2026-12-15'); renamed.cats[0].name = 'Mine';
  assert.ok(!isUntouchedSample(renamed, sample));
  const reweighed = sampleAsOf(sample, '2026-12-15'); reweighed.cats[1].weightLog[0].date = '2026-11-01';
  assert.ok(!isUntouchedSample(reweighed, sample));
});
test('roundToEditorPrecision keeps reproduction data only where the editors show it (same as Swift)', () => {
  const queen = { status: 'gestation', litterSize: 4, lactationWeek: 3, preBreedingWeightKg: 4.0004 };
  const load = (sex, neutered, reproduction = queen) => {
    const p = clone(); Object.assign(p.cats[0].profile, { sex, neutered, reproduction: { ...reproduction } });
    return roundToEditorPrecision(parsePlan(p)).cats[0].profile.reproduction;
  };
  const none = { status: 'none', litterSize: null, lactationWeek: null, preBreedingWeightKg: null };
  // A file can say this; the editors hide the field for these cats, and the engine would calculate for a queen.
  assert.deepEqual(load('male', 'no'), none); assert.deepEqual(load('male', 'unknown'), none);
  assert.deepEqual(load('female', 'yes'), none); assert.deepEqual(load('unknown', 'yes'), none);
  // Where it applies, only the fields of the status stay.
  assert.deepEqual(load('female', 'no'), { status: 'gestation', litterSize: null, lactationWeek: null, preBreedingWeightKg: 4 });
  assert.deepEqual(load('unknown', 'unknown', { ...queen, status: 'lactation' }), { status: 'lactation', litterSize: 4, lactationWeek: 3, preBreedingWeightKg: null });
  const p = clone(); Object.assign(p.cats[0].profile, { sex: 'male', neutered: 'yes', reproduction: { ...queen } });
  assert.equal(calculatePlan(parsePlan(p), { asOf: '2026-10-09' }).cats[0].estimate.stage, 'gestation', 'the engine alone takes the file at its word');
  assert.equal(calculatePlan(roundToEditorPrecision(parsePlan(p)), { asOf: '2026-10-09' }).cats[0].estimate.stage, 'adult');
});
test('roundToEditorPrecision also rounds shares (still 100 %) and analysis percentages, unless the result would be invalid (same as Swift)', () => {
  const p = clone();
  p.activities = [{ id: 'a', label: 'A', sharePercent: 33.333 }, { id: 'b', label: 'B', sharePercent: 33.333 }, { id: 'c', label: 'C', sharePercent: 33.334 }];
  p.foods[0].analysis = { protein: 10.556, fat: 5.004, fibre: 1, ash: 2, moisture: 80.001, kind: 'prepared' };
  const r = roundToEditorPrecision(parsePlan(p));
  assert.deepEqual(r.activities.map(a => a.sharePercent), [33.33, 33.33, 33.34]);
  assert.deepEqual(r.foods[0].analysis, { protein: 10.56, fat: 5, fibre: 1, ash: 2, moisture: 80, kind: 'prepared' });
  assert.deepEqual(roundToEditorPrecision(r), r, 'idempotent');
  // Each constituent rounds up, so the rounded total (100.02 %) would be invalid: the plan keeps those exact values.
  p.foods[0].analysis = { protein: 20.006, fat: 5.006, fibre: 2.006, ash: 2.976, moisture: 70.006, kind: 'prepared' };
  const kept = roundToEditorPrecision(parsePlan(p));
  assert.deepEqual(kept.foods[0].analysis, p.foods[0].analysis);
  assert.equal(kept.cats[0].weightKg, parsePlan(p).cats[0].weightKg);
});
test('JSON round-trip keeps all known user input fields', () => assert.deepEqual(parsePlanJSON(planToJSON(seed)), seed));
test('JSON export writes explicit nulls for empty nullable fields', () => {
  const p = clone(); delete p.foods[1].analysis; delete p.cats[0].profile.birthDate; delete p.cats[0].profile.idealWeightSource;
  const json = JSON.parse(planToJSON(p));
  assert.equal(json.schemaVersion, 2); assert.equal(json.foods[1].analysis, null); assert.equal(json.cats[0].profile.birthDate, null);
  assert.equal(json.cats[0].profile.idealWeightSource, null); assert.equal(json.cats[1].profile.idealWeightSource, 'estimate');
});
test('unknown fields are ignored', () => assert.deepEqual(parsePlan({ ...seed, future: 'ignored' }), seed));
test('calculation does not mutate user input', () => { const p = clone(), original = JSON.stringify(p); calculatePlan(p, opts); assert.equal(JSON.stringify(p), original); });
test('calculatePlan requires a strict asOf date', () => {
  for (const bad of [undefined, {}, { asOf: '2026-2-1' }, { asOf: '2026-02-30' }, { asOf: 20261009 }])
    assert.throws(() => calculatePlan(seed, bad), PlanError);
});
test('CSV escapes commas, quotes, line breaks and formula-like names', () => {
  const p = clone(); p.cats[0].name = '=HYPERLINK("x")'; p.cats[1].name = 'A, "B"';
  p.cats[2].profile.birthDate = null;
  const csv = planToCSV(p, opts); assert.ok(csv.includes(`"'=HYPERLINK(""x"")"`)); assert.ok(csv.includes('"A, ""B"""'));
  assert.ok(csv.includes('Balance food rounded (g/day)')); assert.ok(csv.includes('"Estimate status"')); assert.ok(csv.includes('"needs-input","",""'));
});
test('CSV starts with a UTF-8 byte-order mark, then the header', () => assert.ok(planToCSV(seed, opts).startsWith('\uFEFF"Cat","Weight (kg)"')));
test('CSV writes fixed meals with two decimals, not float noise', () => {
  assert.ok(planToCSV(seed, opts).split('\r\n')[1].startsWith('"Luna","4","maintain","190","170.00","159.13","0"'));
});
test('CSV prints the estimate start as the apps do: never below the floor', () => {
  const p = clone(); Object.assign(p.cats[0], { weightKg: 3.5, goal: 'loss' }); Object.assign(p.cats[0].profile, { bcs: 6, verifiedIntakeKcal: 120 });
  const e = calculatePlan(p, opts).cats[0].estimate;
  assert.equal(e.startKcal, e.floorKcal); close(e.floorKcal, 100.0589197322151); // nearest whole kcal is 100, below the floor
  assert.ok(planToCSV(p, opts).split('\r\n')[1].includes('"ok","101","100–113"'));
});
test('CSV includes the estimate start and range when available', () => {
  const row = planToCSV(seed, opts).split('\r\n')[2];
  const e = calculatePlan(seed, opts).cats[1].estimate;
  assert.ok(row.includes(`"ok","${e.startKcal.toFixed(0)}","${e.lowKcal.toFixed(0)}–${e.highKcal.toFixed(0)}"`), row);
  assert.ok(row.includes('"Example dry food, adult"'));
});
for (const [name, mutate] of [
  ['future schema', p => p.schemaVersion = 3], ['string number', p => p.cats[0].targetKcal = '220'],
  ['NaN', p => p.cats[0].weightKg = NaN], ['infinity', p => p.cats[0].targetKcal = Infinity],
  ['negative grams', p => p.cats[0].meals[0].grams = -1], ['zero energy', p => p.foods[3].energyPerUnit = 0],
  ['implausible energy unit/value', p => p.foods[3].energyPerUnit = 50000],
  ['unknown unit', p => p.foods[3].energyUnit = 'kcal/cup'], ['duplicate food ID', p => p.foods[1].id = p.foods[0].id],
  ['duplicate cat ID', p => p.cats[1].id = p.cats[0].id], ['duplicate meal ID', p => p.cats[0].meals[1].id = p.cats[0].meals[0].id],
  ['missing food reference', p => p.cats[0].meals[0].foodId = 'missing'], ['missing balance food reference', p => p.cats[0].balanceFoodId = 'missing'],
  ['zero cats', p => p.cats = []], ['blank name', p => p.cats[0].name = '  '],
  ['shares not 100', p => p.activities[0].sharePercent = 29], ['negative share', p => p.activities[0].sharePercent = -1],
  ['too many meals', p => p.cats[0].meals = Array.from({ length: 25 }, (_, i) => ({ ...p.cats[0].meals[0], id: `m${i}` }))],
]) test(`rejects invalid input: ${name}`, () => { const p = clone(); mutate(p); assert.throws(() => parsePlan(p), PlanError); });
test('invalid JSON and oversized files are rejected', () => {
  assert.throws(() => parsePlanJSON('{'), /invalid JSON/);
  assert.throws(() => parsePlanJSON(' '.repeat(10 * 1_048_576 + 1)), /maximum size/);
});
test('RER rejects invalid weights', () => { for (const n of [0, -1, NaN, Infinity]) assert.throws(() => rer(n)); });
test('invalid allocation arguments are rejected', () => { assert.throws(() => allocateRounded(-1, seed.activities)); assert.throws(() => allocateRounded(5, [])); });
test('200 deterministic scenarios conserve calories and enrichment portions', () => {
  let state = 73; const random = () => ((state = (1664525 * state + 1013904223) >>> 0) / 4294967296);
  for (let i = 0; i < 200; i++) {
    const p = clone(); p.cats.forEach(c => { c.targetKcal = 180 + random() * 160; c.extraKcal = random() * 20; c.meals.forEach(m => { m.grams = random() * 100; }); });
    const r = calculatePlan(p, opts);
    r.cats.forEach((c, index) => {
      assert.ok(c.balanceGramsExact >= 0); assert.equal(c.activities.reduce((n, a) => n + a.roundedGrams, 0), c.balanceGramsRounded);
      close(c.fixedKcal + c.extraKcal + c.balanceKcal, p.cats[index].targetKcal + c.overBudgetKcal);
    });
  }
});
test('calculatePlan never changes targetKcal, whatever the profile, estimate or trend', () => {
  let state = 11; const random = () => ((state = (1664525 * state + 1013904223) >>> 0) / 4294967296);
  const pick = list => list[Math.floor(random() * list.length)];
  for (let i = 0; i < 300; i++) {
    const p = clone();
    p.cats.forEach(c => {
      c.goal = pick(['loss', 'maintain', 'gain']); c.targetSource = pick(['provisional', 'owner', 'veterinarian']);
      Object.assign(c.profile, { birthDate: null, approxAgeYears: pick([null, 0.3, 2, 8, 13]), neutered: pick(['yes', 'no', 'unknown']), bcs: pick([null, 2, 4, 5, 7, 9]),
        mcs: pick([null, 'normal', 'severe']), lifestyle: pick([null, 'sedentary', 'active']), idealWeightKg: pick([null, 3.5]),
        expectedAdultWeightKg: pick([null, 4.5]), verifiedIntakeKcal: pick([null, 120, 250]), medical: pick([[], ['ckd'], ['not-eating']]) });
      c.profile.idealWeightSource = c.profile.idealWeightKg === null ? null : pick(['veterinarian', 'estimate']);
      c.weightLog = [{ id: 'a', date: '2026-09-11', weightKg: c.weightKg * (0.9 + random() * 0.2), bcs: null },
        { id: 'b', date: '2026-10-09', weightKg: c.weightKg, bcs: pick([null, 4, 6]) }];
    });
    const before = p.cats.map(c => c.targetKcal);
    const r = calculatePlan(p, opts);
    assert.deepEqual(p.cats.map(c => c.targetKcal), before);
    r.cats.forEach((c, index) => close(c.fixedKcal + c.extraKcal + c.balanceKcal, before[index] + c.overBudgetKcal));
    assert.equal(r.totals.targetKcal, before.reduce((a, b) => a + b, 0));
  }
});
test('CSV "Calories after rounding" cell shows 101.125 as 101.13 (half rounds up)', () => {
  const food = (id, type, energyPerUnit) => ({ id, name: id, type, energyPerUnit, energyUnit: 'kcal/100g', energySource: 'label', completeness: 'complete', lifeStageClaim: 'adult', analysis: null, note: '' });
  const p = clone(); p.foods = [food('wet', 'wet', 62.5), food('dry', 'dry', 350)]; p.cats = [p.cats[0]];
  Object.assign(p.cats[0], { targetKcal: 100, extraKcal: 0, balanceFoodId: 'dry', meals: [{ id: 'm1', label: 'Wet', foodId: 'wet', grams: 5 }] });
  assert.equal(calculatePlan(p, opts).cats[0].roundedDailyKcal, 101.125);
  assert.ok(planToCSV(p, opts).split('\r\n')[1].includes('"101.13"'));
});
test('a float-level overshoot of the target is not reported as over budget', () => {
  const p = clone(); p.cats[0].extraKcal = 0;
  p.cats[0].targetKcal = calculatePlan(p, opts).cats[0].fixedKcal - 1e-12;
  const r = calculatePlan(p, opts).cats[0];
  assert.equal(r.warnings.includes('over-budget'), false);
  assert.equal(r.overBudgetKcal, 0);
});
