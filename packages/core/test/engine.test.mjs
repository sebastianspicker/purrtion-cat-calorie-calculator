import test from 'node:test';
import assert from 'node:assert/strict';
import { calculatePlan, estimateEnergy, rer, mer, meKcalPer100g, atwaterKcalPer100g, analyseFood, nfe, weightSeries, trendStops, trendFor,
  checkNutrition, idealWeightOf, ageInDays, effectiveBcs, stageOf, kittenBandMultiplier, weightLossStartKcal, isISODate, daysBetween, todayLocalISO, kcalPerGram, defaultProfile,
  messages, energyModel, catIcons, birthDateFromAge, staleTrendDate } from '../../../dist/web/packages/core/src/index.js';
const asOf = '2026-10-09';
const near = (actual, expected, tolerance = 1e-9) => assert.ok(Math.abs(actual - expected) <= tolerance * Math.max(1, Math.abs(expected)), `${actual} ≠ ${expected}`);
const round2 = (actual, expected) => assert.equal(Math.round(actual * 100) / 100, expected, `${actual} does not round to ${expected}`);
const day = offset => new Date(Date.parse(`${asOf}T00:00:00Z`) + offset * 86400000).toISOString().slice(0, 10);
const cat = (o = {}, p = {}) => ({ id: 'c', name: 'Cat', weightKg: 4, goal: 'maintain', targetKcal: 190, targetSource: 'owner', extraKcal: 0,
  balanceFoodId: 'dry', meals: [], weightLog: [], ...o, profile: { ...defaultProfile(), approxAgeYears: 5, neutered: 'yes', bcs: 5, ...p } });
const wet = { moisture: 78, protein: 10, fat: 5, fibre: 0.5, ash: 2, kind: 'prepared' };
const dry = { moisture: 8, protein: 34, fat: 14, fibre: 3, ash: 7, kind: 'prepared' };

test('gain range remains ordered when a stored ideal weight makes the floor bind', () => {
  const e = estimateEnergy(cat({ goal: 'gain' }, { bcs: 4, lifestyle: 'sedentary', idealWeightKg: 8, idealWeightSource: 'veterinarian' }), asOf);
  assert.equal(e.equation, 'adult-gain');
  round2(e.floorKcal, 199.79);
  near(e.lowKcal, e.floorKcal); near(e.startKcal, e.floorKcal); near(e.highKcal, e.floorKcal);
  // Independent interval invariants over the accepted weight bounds and all adult goals.
  for (const weightKg of [0.1, 1, 4, 8, 40]) for (const idealWeightKg of [0.1, 1, 4, 8, 40])
    for (const lifestyle of ['sedentary', 'typical', 'active']) for (const goal of ['gain', 'maintain', 'loss']) {
      const result = estimateEnergy(cat({ weightKg, goal }, { bcs: 4, lifestyle, idealWeightKg, idealWeightSource: 'veterinarian' }), asOf);
      assert.ok(result.floorKcal <= result.lowKcal && result.lowKcal <= result.startKcal && result.startKcal <= result.highKcal,
        JSON.stringify({ weightKg, idealWeightKg, lifestyle, goal, result }));
    }
});

test('all trend reductions refer if a ten-percent cut crosses the floor', () => {
  for (const goal of ['maintain', 'gain', 'loss']) for (const targetKcal of [100, 120, 140, 190]) {
    const weightLog = [{ id: 'a', date: day(-21), weightKg: 4, bcs: null },
      { id: 'b', date: day(0), weightKg: goal === 'loss' ? 4 : 4.15, bcs: null }];
    const c = cat({ goal, targetKcal, weightKg: weightLog[1].weightKg, weightLog },
      { bcs: goal === 'gain' ? 4 : goal === 'loss' ? 6 : 5 });
    const before = structuredClone(c), series = weightSeries(c, asOf);
    const e = estimateEnergy(c, asOf, trendStops(c, series, stageOf(c, asOf)));
    const suggestion = trendFor(c, asOf, e, series).suggestion;
    assert.ok(suggestion);
    if (0.9 * targetKcal < e.floorKcal) {
      assert.deepEqual(suggestion, { action: 'refer', reason: 'at-floor', suggestedKcal: null });
    } else {
      assert.equal(suggestion.action, 'decrease'); near(suggestion.suggestedKcal, 0.9 * targetKcal);
      assert.ok(suggestion.suggestedKcal < targetKcal && suggestion.suggestedKcal >= e.floorKcal);
    }
    assert.deepEqual(c, before, 'suggestions must not mutate the plan');
  }
});

test('SCIENCE.md §12.2 anchors: MER, RER, kitten NRC, gestation, lactation, weight loss', () => {
  round2(mer(75, 4), 189.86); round2(mer(100, 4), 253.15); round2(rer(4), 197.99);
  round2(estimateEnergy(cat({ weightKg: 2 }, { approxAgeYears: null, birthDate: day(-91), expectedAdultWeightKg: 4 }), asOf).startKcal, 266.32);
  const queen = reproduction => cat({}, { approxAgeYears: 3, reproduction: { status: 'none', litterSize: null, lactationWeek: null, preBreedingWeightKg: null, ...reproduction } });
  round2(estimateEnergy(queen({ status: 'gestation', preBreedingWeightKg: 4 }), asOf).startKcal, 354.41);
  round2(estimateEnergy(queen({ status: 'lactation', litterSize: 4, lactationWeek: 4 }), asOf).startKcal, 541.15);
  round2(estimateEnergy(cat({ weightKg: 6, goal: 'loss' }, { bcs: 8 }), asOf).startKcal, 167.17);
});
test('SCIENCE.md §12.2 weight-loss vectors (D1): 80 % of the lower of RER and MER at ideal weight; verified intake', () => {
  const ibw = 6 / 1.3, floor = 0.6 * rer(ibw), loss = p => estimateEnergy(cat({ weightKg: 6, goal: 'loss' }, { bcs: 8, ...p }), asOf);
  round2(floor, 132.25);
  round2(weightLossStartKcal(ibw, 75, null, floor), 167.17); round2(weightLossStartKcal(ibw, 63.5, null, floor), 141.54);
  round2(weightLossStartKcal(ibw, 100, null, floor), 176.34);
  round2(weightLossStartKcal(ibw, 75, 200, floor), 160); round2(weightLossStartKcal(ibw, 75, 150, floor), 132.25);
  assert.equal(weightLossStartKcal(ibw, 75, 120, floor), null);
  const sedentary = loss({ lifestyle: 'sedentary' });
  round2(sedentary.startKcal, 141.54); assert.ok(sedentary.startKcal < mer(63.5, ibw)); near(sedentary.coefficient, 0.8);
  round2(loss({ lifestyle: 'active' }).startKcal, 176.34);
  round2(loss({ verifiedIntakeKcal: 200 }).startKcal, 160); round2(loss({ verifiedIntakeKcal: 150 }).startKcal, 132.25);
  const refer = loss({ verifiedIntakeKcal: 120 });
  assert.equal(refer.status, 'refer'); assert.deepEqual(refer.reasons, ['verified-intake-below-floor']);
  assert.equal(refer.startKcal, null); assert.equal(refer.idealWeight, null); assert.deepEqual(refer.notes, []);
});
test('SCIENCE.md §12.2 kitten vectors (D4): interpolated band, transition by age and by weight, cap on the start only', () => {
  const kitten = (bw, years, p = {}) => estimateEnergy(cat({ weightKg: bw }, { approxAgeYears: years, ...p }), asOf);
  near(kittenBandMultiplier(1, [2, 1.75, 1.5]), 2); near(kittenBandMultiplier(4, [2, 1.75, 1.5]), 2 - 2 / 4.5 * 0.25);
  near(kittenBandMultiplier(11, [2.5, 2, 1.5]), 1.5);
  const nrc4 = kitten(2, 1 / 3, { expectedAdultWeightKg: 4, neutered: 'no', lifestyle: null });
  round2(nrc4.startKcal, 266.32); round2(nrc4.lowKcal, 225.40); round2(nrc4.highKcal, 362.41); assert.ok(!nrc4.notes.includes('kitten-transition'));
  round2(kitten(2, 1 / 3, { neutered: 'no', lifestyle: null }).startKcal, 293.91);
  const age = kitten(3.4, 11 / 12, { expectedAdultWeightKg: 4 });
  round2(age.startKcal, 230.85); assert.equal(Math.round(age.lowKcal * 10) / 10, 144.7); assert.equal(Math.round(age.highKcal * 10) / 10, 340.6);
  assert.ok(age.notes.includes('kitten-transition'));
  round2(kitten(3.4, 11 / 12).startKcal, 234.13);
  round2(kitten(3.6, 0.75, { expectedAdultWeightKg: 4 }).startKcal, 233.54);
  const capped = kitten(0.8, 2 / 12, { expectedAdultWeightKg: 4, neutered: 'no', lifestyle: null });
  round2(capped.startKcal, 148.03); assert.ok(capped.notes.includes('clamped-high')); assert.ok(capped.highKcal > capped.startKcal * 1.1 - 1e-9);
  const bandCapped = kitten(1, 2 / 12, { neutered: 'no', lifestyle: null });
  near(bandCapped.startKcal, 2.5 * rer(1)); assert.ok(bandCapped.notes.includes('clamped-high'));
});
test('reaching estimated adult weight keeps kitten protections and refers for growth assessment', () => {
  for (const months of [2, 8, 11.9]) for (const weightKg of [4, 4.1]) for (const goal of ['maintain', 'loss', 'gain']) {
    const c = cat({ weightKg, goal }, { approxAgeYears: months / 12, expectedAdultWeightKg: 4, bcs: 8 });
    const before = structuredClone(c), e = estimateEnergy(c, asOf);
    assert.equal(stageOf(c, asOf), 'kitten'); assert.equal(e.lifeStageLabel, 'kitten');
    assert.equal(e.status, 'refer'); assert.deepEqual(e.reasons, ['kitten-adult-weight-reached']);
    assert.equal(e.startKcal, null); assert.equal(e.equation, null); assert.equal(e.floorKcal, null);
    assert.equal(trendFor(c, asOf, e, weightSeries(c, asOf)).nextWeighInDays, 7);
    assert.equal(trendFor(c, asOf, e, weightSeries(c, asOf)).suggestion, null);
    assert.deepEqual(checkNutrition(c, e, [], 0), { status: 'not-applicable' });
    assert.deepEqual(c, before);
  }
  const missing = estimateEnergy(cat({ weightKg: 4.1 }, { approxAgeYears: 8 / 12, expectedAdultWeightKg: 4, neutered: 'unknown', bcs: null }), asOf);
  assert.equal(missing.status, 'refer'); assert.deepEqual(missing.missing, []);
  const below = cat({ weightKg: 3.9 }, { approxAgeYears: 8 / 12, expectedAdultWeightKg: 4 });
  assert.equal(estimateEnergy(below, asOf).equation, 'kitten-nrc');
  below.profile.approxAgeYears = 1; below.weightKg = 4;
  assert.equal(stageOf(below, asOf), 'adult'); assert.equal(estimateEnergy(below, asOf).status, 'ok');
  const stalled = cat({ weightKg: 4, weightLog: [{ id: 'a', date: day(-7), weightKg: 4, bcs: null }, { id: 'b', date: day(0), weightKg: 4, bcs: null }] },
    { approxAgeYears: 8 / 12, expectedAdultWeightKg: 4 });
  assert.deepEqual(trendStops(stalled, weightSeries(stalled, asOf), stageOf(stalled, asOf)), ['kitten-not-growing']);
});
test('SCIENCE.md §10.4 food anchors: wet ME4 99.25 / Atwater 93.25, dry ME4 379.5 / Atwater 357.0', () => {
  near(meKcalPer100g(wet), 99.2455); round2(meKcalPer100g(wet), 99.25); near(atwaterKcalPer100g(wet), 93.25);
  assert.equal(meKcalPer100g(dry).toFixed(1), '379.5'); near(atwaterKcalPer100g(dry), 357); near(nfe(wet), 4.5); near(nfe(dry), 34);
});
test('fresh food uses 4P + 8.5F + 4NFE and missing dry moisture assumes 8 %', () => {
  near(meKcalPer100g({ moisture: 70, protein: 18, fat: 9, fibre: 0.5, ash: 1.5, kind: 'fresh' }), 152.5);
  near(meKcalPer100g({ ...dry, moisture: null }), meKcalPer100g(dry));
  const result = analyseFood({ id: 'd', name: 'D', type: 'dry', energyPerUnit: 380, energyUnit: 'kcal/100g', energySource: 'label', completeness: 'complete',
    lifeStageClaim: 'adult', analysis: { ...dry, moisture: null }, note: '' });
  assert.deepEqual(result.warnings, ['assumed-moisture']); assert.equal(result.moisture, 8); assert.equal(result.method, 'fediaf-4-step');
});
test('food analysis derived values and warnings', () => {
  const food = { id: 'w', name: 'W', type: 'wet', energyPerUnit: 60, energyUnit: 'kcal/100g', energySource: 'label', completeness: 'complete',
    lifeStageClaim: 'all', analysis: wet, note: '' };
  const r = analyseFood(food), me = meKcalPer100g(wet);
  assert.deepEqual(r.warnings, ['label-energy-mismatch']);
  near(r.dryMatter.protein, 10 / 22 * 100); near(r.proteinGPer1000kcal, 10 / me * 1000); near(r.fatGPer1000kcal, 5 / me * 1000);
  near(r.carbGPer100kcal, 4.5 / me * 100);
  near(r.energySharePercent.protein + r.energySharePercent.fat + r.energySharePercent.carbohydrate, 100);
  assert.deepEqual(analyseFood({ ...food, energyPerUnit: 99 }).warnings, []);
  assert.deepEqual(analyseFood({ ...food, energySource: 'analysis', energyPerUnit: null }).warnings, []);
  assert.deepEqual(analyseFood({ ...food, energyPerUnit: 97, analysis: { moisture: 75, protein: 20, fat: 2, fibre: 0, ash: 3, kind: 'fresh' } }).warnings, ['atwater-disagreement']);
  assert.equal(analyseFood({ ...food, analysis: null }), null);
  near(kcalPerGram({ ...food, energySource: 'analysis', energyPerUnit: null }), me / 100);
  near(kcalPerGram(food), 0.6);
});
test('estimator: status precedence and null kcal fields for refer and needs-input', () => {
  const refer = estimateEnergy(cat({}, { bcs: 3, neutered: 'unknown' }), asOf);
  assert.equal(refer.status, 'refer'); assert.deepEqual(refer.reasons, ['bcs-low']); assert.deepEqual(refer.missing, ['neutered']);
  for (const key of ['startKcal', 'lowKcal', 'highKcal', 'floorKcal', 'referenceBand', 'comparison', 'equation']) assert.equal(refer[key], null, key);
  near(refer.rerKcal, rer(4));
  const needs = estimateEnergy(cat({}, { bcs: null }), asOf);
  assert.equal(needs.status, 'needs-input'); assert.deepEqual(needs.missing, ['bcs']); assert.equal(needs.startKcal, null);
  const trendStop = estimateEnergy(cat(), asOf, ['rapid-weight-change']);
  assert.equal(trendStop.status, 'refer'); assert.deepEqual(trendStop.reasons, ['rapid-weight-change']);
});
test('estimator: stage, life-stage label and age from birth date or approximate age', () => {
  const at = p => estimateEnergy(cat({}, { approxAgeYears: null, ...p }), asOf);
  assert.equal(at({ birthDate: '2016-10-09' }).stage, 'adult'); assert.equal(at({ birthDate: '2016-10-09' }).lifeStageLabel, 'mature-adult');
  assert.equal(at({ birthDate: '2015-10-08' }).stage, 'senior');
  assert.equal(at({ approxAgeYears: 2 }).lifeStageLabel, 'young-adult');
  assert.deepEqual(at({ birthDate: '2027-01-01' }).missing, ['age']);
  near(ageInDays(cat({}, { approxAgeYears: 2 }).profile, asOf), 730.5);
  assert.equal(stageOf(cat({}, { approxAgeYears: 0.1 }), asOf), 'neonate');
  assert.equal(stageOf(cat({}, { endOfLife: true }), asOf), 'end-of-life');
});
test('estimator: ideal weight from veterinarian, stored estimate, BCS or current weight', () => {
  assert.deepEqual(idealWeightOf(cat({}, { idealWeightKg: 3.5, idealWeightSource: 'veterinarian' }), 8), { kg: 3.5, lowKg: 3.5, highKg: 3.5, source: 'veterinarian' });
  const stored = idealWeightOf(cat({ weightKg: 5.4 }, { idealWeightKg: 4.6, idealWeightSource: 'estimate' }), 6);
  assert.equal(stored.source, 'estimate'); near(stored.kg, 4.6); near(stored.lowKg, 4.6 * 0.9); near(stored.highKg, 4.6 * 1.1);
  const bcs = idealWeightOf(cat({ weightKg: 6 }), 8); near(bcs.kg, 6 / 1.3); near(bcs.lowKg, 6 / 1.3 * 0.9); assert.equal(bcs.source, 'bcs-estimate');
  assert.equal(idealWeightOf(cat(), 5).source, 'current');
});
test('estimator: the profile BCS wins; otherwise the latest logged BCS on or before asOf', () => {
  const c = cat({ weightLog: [{ id: 'a', date: day(-9), weightKg: 4, bcs: 7 }, { id: 'b', date: day(-3), weightKg: 4, bcs: null },
    { id: 'c', date: day(10), weightKg: 4, bcs: 2 }] });
  assert.equal(effectiveBcs(c, asOf), 5);
  c.profile.bcs = null; assert.equal(effectiveBcs(c, asOf), 7);
  c.weightLog[0].bcs = null; assert.equal(effectiveBcs(c, asOf), null);
});
test('estimator: floor, clamps, comparison and recently-neutered cadence', () => {
  const loss = estimateEnergy(cat({ weightKg: 6, goal: 'loss', targetKcal: 110 }, { bcs: 8 }), asOf);
  near(loss.floorKcal, 0.6 * rer(6 / 1.3)); assert.ok(loss.lowKcal >= loss.floorKcal);
  assert.equal(loss.comparison.belowFloor, true); assert.equal(loss.comparison.differsOver30Percent, true); assert.equal(loss.comparison.belowRange, true);
  const clamped = estimateEnergy(cat({ weightKg: 1 }, { lifestyle: 'active' }), asOf);
  near(clamped.startKcal, 1.4 * rer(1)); assert.ok(clamped.notes.includes('clamped-high'));
  const neutered = cat({}, { neuteredDate: day(-182) });
  assert.ok(estimateEnergy(neutered, asOf).notes.includes('recently-neutered'));
  assert.equal(trendFor(neutered, asOf, estimateEnergy(neutered, asOf), weightSeries(neutered, asOf)).nextWeighInDays, 14);
  assert.ok(!estimateEnergy(cat({}, { neuteredDate: day(-183) }), asOf).notes.includes('recently-neutered'));
  // An imported date on a cat that is not (known to be) neutered is ignored, as the editors clear it.
  for (const status of ['no', 'unknown']) assert.ok(!estimateEnergy(cat({}, { neutered: status, neuteredDate: day(-20) }), asOf).notes.includes('recently-neutered'));
});
test('estimator: W is the ideal weight whenever it is below the current weight (D2)', () => {
  const vet = estimateEnergy(cat({ weightKg: 5 }, { idealWeightKg: 4.5, idealWeightSource: 'veterinarian' }), asOf);
  near(vet.weightUsedKg, 4.5); near(vet.startKcal, mer(75, 4.5)); assert.equal(Math.round(vet.startKcal * 10) / 10, 205.5);
  near(estimateEnergy(cat({ weightKg: 5, goal: 'gain' }, { bcs: 4, idealWeightKg: 4.8, idealWeightSource: 'veterinarian' }), asOf).startKcal, 1.15 * mer(75, 4.8));
  near(estimateEnergy(cat({ weightKg: 4 }, { idealWeightKg: 4.5, idealWeightSource: 'veterinarian' }), asOf).weightUsedKg, 4);
});
test('estimator: chronic medical flags give reference-only maintenance at current weight', () => {
  const e = estimateEnergy(cat({ weightKg: 5, goal: 'loss' }, { bcs: 8, medical: ['diabetes'] }), asOf);
  assert.equal(e.status, 'reference-only'); assert.equal(e.equation, 'adult-fediaf'); near(e.startKcal, mer(75, 5));
  assert.deepEqual(e.notes, ['diabetes-low-carb-info', 'medical-vet-plan']);
});
test('trend: of two imported weigh-ins on one date, the one with the larger id is the latest, whatever the list order', () => {
  for (const log of [[{ id: 'a', date: day(-1), weightKg: 4, bcs: null }, { id: 'b', date: day(-1), weightKg: 4.2, bcs: null }],
    [{ id: 'b', date: day(-1), weightKg: 4.2, bcs: null }, { id: 'a', date: day(-1), weightKg: 4, bcs: null }]])
    assert.equal(weightSeries(cat({ weightLog: log }), asOf).latest.id, 'b');
});
test('trend: least-squares rate, 28-day window and change', () => {
  const c = cat({ weightLog: [{ id: 'old', date: day(-60), weightKg: 3, bcs: null }, { id: 'a', date: day(-28), weightKg: 4, bcs: null },
    { id: 'b', date: day(-14), weightKg: 3.9, bcs: null }, { id: 'c', date: day(0), weightKg: 3.85, bcs: null }, { id: 'future', date: day(1), weightKg: 9, bcs: null }] });
  const s = weightSeries(c, asOf);
  assert.equal(s.entries.length, 4); assert.equal(s.spanDays, 28); // the window starts at 'a': 'old' would make the change +28 %
  const xs = [0, 14, 28], ys = [4, 3.9, 3.85], mx = 14, my = (4 + 3.9 + 3.85) / 3;
  const slope = xs.reduce((n, x, i) => n + (x - mx) * (ys[i] - my), 0) / xs.reduce((n, x) => n + (x - mx) ** 2, 0);
  near(s.ratePercentPerWeek, slope * 7 / my * 100); near(s.change28dPercent, -3.75);
  assert.deepEqual(trendStops(c, s, 'adult'), []);
  const short = weightSeries(cat({ weightLog: [{ id: 'a', date: day(-6), weightKg: 4, bcs: null }, { id: 'b', date: day(0), weightKg: 4.1, bcs: null }] }), asOf);
  assert.equal(short.ratePercentPerWeek, null); assert.equal(short.change28dPercent, null);
});
test('trend: a change of exactly 2, 5 or 8 % counts at every weight, whatever the division rounds to', () => {
  const log = (a, b) => [{ id: 'a', date: day(-28), weightKg: a, bcs: null }, { id: 'b', date: day(0), weightKg: b, bcs: null }];
  const run = c => {
    const series = weightSeries(c, asOf), stops = trendStops(c, series, stageOf(c, asOf));
    return { stops, suggestion: trendFor(c, asOf, estimateEnergy(c, asOf, stops), series).suggestion };
  };
  // (5.7 − 6) / 6 × 100 is −4.9999999999999964 in floating point; (3.8 − 4) / 4 × 100 is −5.000000000000004.
  assert.ok(weightSeries(cat({ weightLog: log(6, 5.7) }), asOf).change28dPercent > -5);
  for (const [a, b] of [[6, 5.7], [4, 3.8], [3, 2.85], [7, 6.65], [3, 3.15], [6, 6.3], [7, 7.35]])
    assert.deepEqual(run(cat({ weightKg: b, weightLog: log(a, b) })).stops, ['rapid-weight-change'], `${a} → ${b}`);
  assert.deepEqual(run(cat({ weightKg: 5.71, weightLog: log(6, 5.71) })).stops, [], 'just under 5 % is no stop');
  // Weight-loss plan: 8 % in 28 days stops the plan (D5); 7.5 → 6.9 computes as −7.999999999999995.
  for (const [a, b] of [[7.5, 6.9], [5, 4.6]])
    assert.deepEqual(run(cat({ goal: 'loss', weightKg: b, weightLog: log(a, b) }, { bcs: 7 })).stops, ['rapid-weight-change'], `${a} → ${b}`);
  // Maintenance: ±2 % asks for a change; 5 → 5.1 computes as 1.9999999999999927.
  for (const [a, b] of [[5, 5.1], [2.5, 2.55]])
    assert.equal(run(cat({ weightKg: b, weightLog: log(a, b) })).suggestion.reason, 'gaining', `${a} → ${b}`);
  for (const [a, b] of [[5, 4.9], [2.5, 2.45]])
    assert.equal(run(cat({ weightKg: b, weightLog: log(a, b) })).suggestion.reason, 'losing', `${a} → ${b}`);
  assert.equal(run(cat({ weightKg: 5.09, weightLog: log(5, 5.09) })).suggestion.reason, 'stable');
});
test('trend: a weekly rate exactly at a limit gives the same result at every weight', () => {
  const log = (a, b) => [{ id: 'a', date: day(-14), weightKg: a, bcs: null }, { id: 'b', date: day(0), weightKg: b, bcs: null }];
  const run = c => {
    const series = weightSeries(c, asOf), stops = trendStops(c, series, stageOf(c, asOf));
    return { rate: series.ratePercentPerWeek, stops, suggestion: trendFor(c, asOf, estimateEnergy(c, asOf, stops), series).suggestion };
  };
  // Exactly -2 %/week (not "faster than 2 %"): 5.1 → 4.9 computes as -1.9999999999999927, 3.06 → 2.94 as -2.0000000000000018.
  assert.ok(run(cat({ weightKg: 4.9, weightLog: log(5.1, 4.9) })).rate > -2 && run(cat({ weightKg: 2.94, weightLog: log(3.06, 2.94) })).rate < -2);
  for (const [a, b] of [[5.1, 4.9], [3.06, 2.94], [4.08, 3.92], [6.12, 5.88], [1.02, 0.98]])
    assert.deepEqual(run(cat({ weightKg: b, weightLog: log(a, b) })).stops, [], `${a} → ${b} is no stop`);
  assert.deepEqual(run(cat({ weightKg: 4.89, weightLog: log(5.1, 4.89) })).stops, ['rapid-weight-change'], 'just over 2 %/week stops');
  // Weight-loss plan: exactly -3 %/week does not stop the plan, exactly -2 is on track, exactly -0.5 is on track.
  const loss = (a, b) => run(cat({ goal: 'loss', weightKg: b, targetKcal: 200, weightLog: log(a, b) }, { bcs: 8 }));
  for (const [a, b] of [[5.15, 4.85], [3.09, 2.91], [6.18, 5.82]]) {
    assert.deepEqual(loss(a, b).stops, [], `${a} → ${b}`); assert.equal(loss(a, b).suggestion.reason, 'loss-too-fast', `${a} → ${b}`);
  }
  for (const [a, b] of [[5.1, 4.9], [3.06, 2.94]]) assert.equal(loss(a, b).suggestion.reason, 'on-track', `${a} → ${b}`);
  for (const [a, b] of [[4.02, 3.98], [6.03, 5.97], [8.04, 7.96]]) assert.equal(loss(a, b).suggestion.reason, 'on-track', `${a} → ${b}`);
  // Exactly -0.25 %/week over 28 days is "slow, recheck" at every weight, not yet a plateau.
  const slow = (a, b) => run(cat({ goal: 'loss', weightKg: b, targetKcal: 200,
    weightLog: [{ id: 'a', date: day(-28), weightKg: a, bcs: null }, { id: 'b', date: day(0), weightKg: b, bcs: null }] }, { bcs: 8 }));
  for (const [a, b] of [[4.02, 3.98], [6.03, 5.97], [2.01, 1.99], [5.025, 4.975]]) assert.equal(slow(a, b).suggestion.reason, 'slow-recheck-2-weeks', `${a} → ${b}`);
  assert.notEqual(slow(6.03, 5.98).suggestion.reason, 'slow-recheck-2-weeks', 'slower than 0.25 %/week over three weeks or more is a plateau');
  // Gain plan: exactly +1 %/week is on track at every weight; more is too fast.
  const gain = (a, b) => run(cat({ goal: 'gain', weightKg: b, targetKcal: 230, weightLog: log(a, b) }, { bcs: 4 }));
  for (const [a, b] of [[3.96, 4.04], [4.95, 5.05], [2.97, 3.03]]) assert.equal(gain(a, b).suggestion.reason, 'on-track', `${a} → ${b}`);
  assert.equal(gain(3.96, 4.05).suggestion.reason, 'gain-too-fast');
});
test('trend: a pregnant or nursing cat is not stopped for a rapid weight change', () => {
  const weightLog = [{ id: 'a', date: day(-28), weightKg: 4, bcs: null }, { id: 'b', date: day(0), weightKg: 4.4, bcs: null }];
  const stops = c => trendStops(c, weightSeries(c, asOf), stageOf(c, asOf));
  const queen = reproduction => cat({ weightKg: 4.4, weightLog }, { sex: 'female', neutered: 'no', reproduction });
  assert.deepEqual(stops(cat({ weightKg: 4.4, weightLog }, { sex: 'female', neutered: 'no' })), ['rapid-weight-change'], 'the same gain without a pregnancy stops');
  assert.deepEqual(stops(queen({ status: 'gestation', litterSize: null, lactationWeek: null, preBreedingWeightKg: 4 })), []);
  assert.deepEqual(stops(queen({ status: 'lactation', litterSize: 4, lactationWeek: 3, preBreedingWeightKg: null })), []);
});
test('trend: a flat series has a rate of exactly 0, so a cat that should gain is told it is not gaining', () => {
  // The mean of 3.7, 3.7, 3.7 is 3.7000000000000006; a slope taken from that mean would be 7e-31, not 0.
  for (const weightKg of [3.7, 4.1, 2.9, 3.3]) for (const days of [[-21, -11, 0], [-21, -14, 0], [-28, -14, -7, 0]]) {
    const c = cat({ goal: 'gain', targetKcal: 230, weightKg, weightLog: days.map((d, i) => ({ id: `w${i}`, date: day(d), weightKg, bcs: null })) }, { bcs: 4 });
    const series = weightSeries(c, asOf);
    assert.equal(series.ratePercentPerWeek, 0, `${weightKg} kg on days ${days}`);
    assert.equal(trendFor(c, asOf, estimateEnergy(c, asOf, trendStops(c, series, stageOf(c, asOf))), series).suggestion.reason, 'not-gaining');
  }
});
test('trend: a series that rises and falls back to its start is "not gaining" too', () => {
  // The slope is exactly 0 on paper; in floating point it comes out as 1.2e-15.
  const points = [[-24, 3.021], [-18, 3.092], [-14, 3.143], [-6, 3.102], [0, 3.027]];
  const c = cat({ goal: 'gain', targetKcal: 230, weightKg: 3.027, weightLog: points.map(([d, weightKg], i) => ({ id: `w${i}`, date: day(d), weightKg, bcs: null })) }, { bcs: 4 });
  const series = weightSeries(c, asOf);
  assert.ok(Math.abs(series.ratePercentPerWeek) < 1e-12 && series.ratePercentPerWeek !== 0, String(series.ratePercentPerWeek));
  assert.equal(trendFor(c, asOf, estimateEnergy(c, asOf, trendStops(c, series, stageOf(c, asOf))), series).suggestion.reason, 'not-gaining');
});
test('trend: stops for rapid change and a kitten that is not growing', () => {
  const log = (a, b, days = 21) => [{ id: 'a', date: day(-days), weightKg: a, bcs: null }, { id: 'b', date: day(0), weightKg: b, bcs: null }];
  const stops = c => trendStops(c, weightSeries(c, asOf), stageOf(c, asOf));
  assert.deepEqual(stops(cat({ weightLog: log(4, 4.2) })), ['rapid-weight-change']);
  assert.deepEqual(stops(cat({ weightLog: log(4, 3.8) })), ['rapid-weight-change']);
  assert.deepEqual(stops(cat({ goal: 'loss', weightLog: log(4, 3.8) })), []);
  assert.deepEqual(stops(cat({ goal: 'loss', weightLog: log(4, 4.2) })), ['rapid-weight-change']);
  // D5: on a weight-loss plan, faster than 3 %/week or 8 % in 28 days stops the plan.
  assert.deepEqual(stops(cat({ goal: 'loss', weightLog: log(6, 5.6, 14) })), ['rapid-weight-change']);
  assert.deepEqual(stops(cat({ goal: 'loss', weightLog: log(6, 5.7, 14) })), []);
  const slowLarge = cat({ goal: 'loss', weightLog: [{ id: 'a', date: day(-28), weightKg: 6, bcs: null }, { id: 'b', date: day(-14), weightKg: 5.6, bcs: null },
    { id: 'c', date: day(0), weightKg: 5.5, bcs: null }] });
  assert.ok(weightSeries(slowLarge, asOf).ratePercentPerWeek > -3); assert.deepEqual(stops(slowLarge), ['rapid-weight-change']);
  assert.deepEqual(stops(cat({ goal: 'gain', weightLog: log(4, 3.81, 14) })), ['rapid-weight-change']);
  const kitten = w => cat({ weightKg: 1.5, weightLog: log(1.5, w, 7) }, { approxAgeYears: 0.3 });
  assert.deepEqual(stops(kitten(1.5)), ['kitten-not-growing']); assert.deepEqual(stops(kitten(1.6)), []);
  assert.deepEqual(stops(cat({ weightKg: 1.5, weightLog: log(1.5, 1.5, 15) }, { approxAgeYears: 0.3 })), []);
  // Growth is intended: a kitten gaining more than 5 % in 4 weeks is not a rapid-change stop.
  assert.deepEqual(stops(cat({ weightKg: 2, weightLog: log(1.5, 2) }, { approxAgeYears: 0.3 })), []);
});
test('trend: suggestions scale the current target and respect the floor', () => {
  const run = c => { const s = weightSeries(c, asOf); const e = estimateEnergy(c, asOf, trendStops(c, s, stageOf(c, asOf))); return trendFor(c, asOf, e, s); };
  const log = (...pairs) => pairs.map(([offset, kg], i) => ({ id: `w${i}`, date: day(offset), weightKg: kg, bcs: null }));
  const loss = (target, weightLog) => run(cat({ weightKg: 6, goal: 'loss', targetKcal: target, weightLog }, { bcs: 8 }));
  assert.deepEqual(loss(200, log([-14, 6], [0, 5.7])).suggestion, { action: 'increase', reason: 'loss-too-fast', suggestedKcal: 200 * 1.1 });
  assert.deepEqual(loss(200, log([-28, 6], [-14, 6], [0, 6])).suggestion, { action: 'decrease', reason: 'plateau', suggestedKcal: 180 });
  assert.deepEqual(loss(200, log([-21, 6], [-7, 6], [0, 6])).suggestion, { action: 'decrease', reason: 'plateau', suggestedKcal: 180 });
  assert.equal(loss(200, log([-20, 6], [-6, 6], [0, 6])).suggestion.action, 'hold');
  const gain = weightLog => run(cat({ goal: 'gain', targetKcal: 230, weightLog }, { bcs: 4 }));
  assert.equal(gain(log([-21, 4], [-7, 4], [0, 3.99])).suggestion.reason, 'not-gaining');
  assert.equal(gain(log([-20, 4], [-6, 4], [0, 3.99])).suggestion.reason, 'on-track');
  assert.deepEqual(loss(140, log([-28, 6], [-14, 6], [0, 6])).suggestion, { action: 'refer', reason: 'at-floor', suggestedKcal: null });
  assert.equal(loss(200, log([-14, 6], [0, 6])).suggestion.action, 'hold');
  assert.equal(loss(200, log([-14, 6], [0, 6])).nextWeighInDays, 14);
  assert.equal(run(cat({ weightLog: log([-14, 4], [0, 4.01]) }, { bcs: null })).suggestion, null);
  assert.equal(run(cat()).suggestion, null);
  assert.equal(run(cat()).nextWeighInDays, 28);
  assert.equal(gain(log([-14, 4], [0, 4])).nextWeighInDays, 14);
  // D8: a cat weighed exactly on the default cadence must still get a 28-day change and a rate (the window is inclusive).
  const onCadence = run(cat({ weightLog: log([-28, 4], [0, 4.12]) }));
  assert.ok(onCadence.change28dPercent !== null && onCadence.ratePercentPerWeek !== null);
  assert.equal(onCadence.suggestion.reason, 'gaining');
  const kitten = run(cat({ weightKg: 2, weightLog: log([-14, 1.8], [0, 2]) }, { approxAgeYears: 0.3 }));
  assert.equal(kitten.suggestion, null); assert.equal(kitten.nextWeighInDays, 7);
});
test('nutrition: protein minimum scaling, IBW protein, diabetic carbohydrate and growth claim', () => {
  const food = (id, analysis, claim = 'adult') => ({ id, name: id, type: 'dry', energyPerUnit: 380, energyUnit: 'kcal/100g', energySource: 'label',
    completeness: 'complete', lifeStageClaim: claim, analysis, note: '' });
  const c = cat({ goal: 'loss', weightKg: 6 }, { bcs: 8, medical: ['diabetes'] }), e = estimateEnergy(cat({ weightKg: 6, goal: 'loss' }, { bcs: 8 }), asOf);
  const r = checkNutrition(c, e, [{ food: food('d', dry), grams: 50 }], 190);
  near(r.proteinG, 17); near(r.proteinPer1000, 17 / 190 * 1000);
  near(r.minProteinPer1000, Math.max(62.5, 6250 / (190 / Math.pow(e.weightUsedKg, 0.67))));
  near(r.carbPercentME, 3.5 * 34 / 357 * 100); assert.deepEqual(r.notes, []);
  assert.deepEqual(r.warnings, ['carb-above-diabetic-threshold', 'protein-below-5g-per-kg-ibw', 'protein-below-minimum']);
  const kittenEstimate = estimateEnergy(cat({}, { approxAgeYears: 0.4 }), asOf);
  const k = checkNutrition(cat(), kittenEstimate, [{ food: food('d', dry), grams: 50 }], 190);
  assert.equal(k.minProteinPer1000, 70); assert.deepEqual(k.warnings, ['growth-claim-missing']);
  const queen = estimateEnergy(cat({}, { approxAgeYears: 3, reproduction: { status: 'gestation', litterSize: null, lactationWeek: null, preBreedingWeightKg: null } }), asOf);
  assert.equal(checkNutrition(cat(), queen, [{ food: food('d', dry, 'growth'), grams: 50 }], 190).minProteinPer1000, 75);
  assert.deepEqual(checkNutrition(cat(), kittenEstimate, [{ food: food('d', dry, 'growth'), grams: 50 }], 190).warnings, []);
  assert.deepEqual(checkNutrition(cat(), e, [{ food: food('x', null), grams: 5 }, { food: food('d', dry), grams: 50 }, { food: food('y', null), grams: 0 }], 190),
    { status: 'incomplete-data', missingFoodIds: ['x'] });
});
test('nutrition (D6): Atwater carbohydrate basis, CKD suppression, weight-loss equation only, not applicable for unusable estimates', () => {
  const food = (id, analysis, energy) => ({ id, name: id, type: 'wet', energyPerUnit: energy, energyUnit: 'kcal/100g', energySource: 'label',
    completeness: 'complete', lifeStageClaim: 'adult', analysis, note: '' });
  const e = estimateEnergy(cat(), asOf), wetFood = food('w', wet, 100), dryFood = food('d', dry, 380);
  round2(checkNutrition(cat(), e, [{ food: wetFood, grams: 100 }], 100).carbPercentME, 16.89);
  round2(checkNutrition(cat(), e, [{ food: dryFood, grams: 100 }], 380).carbPercentME, 33.33);
  round2(checkNutrition(cat(), e, [{ food: wetFood, grams: 100 }, { food: dryFood, grams: 30 }], 214).carbPercentME, 25.68);
  const ckdCat = cat({ weightKg: 5 }, { medical: ['ckd'] }), ckd = checkNutrition(ckdCat, estimateEnergy(ckdCat, asOf), [{ food: dryFood, grams: 39 }], 148.2);
  assert.ok(ckd.proteinPer1000 < ckd.minProteinPer1000); assert.deepEqual(ckd.warnings, []); assert.deepEqual(ckd.notes, ['ckd-protein-vet']);
  // A loss goal that falls back to maintenance (loss not indicated) does not get the 5 g/kg IBW check.
  const notIndicated = cat({ goal: 'loss' }), ni = estimateEnergy(notIndicated, asOf);
  assert.equal(ni.equation, 'adult-fediaf'); assert.deepEqual(checkNutrition(notIndicated, ni, [{ food: wetFood, grams: 190 }], 190).warnings, []);
  assert.deepEqual(checkNutrition(cat(), estimateEnergy(cat({}, { bcs: null }), asOf), [{ food: wetFood, grams: 100 }], 100), { status: 'not-applicable' });
  assert.deepEqual(checkNutrition(cat(), estimateEnergy(cat({}, { bcs: 3 }), asOf), [{ food: food('x', null, 100), grams: 100 }], 100), { status: 'not-applicable' });
});
test('nutrition is computed from rounded balance grams and food energy only', () => {
  const plan = { schemaVersion: 2, name: 'N', activities: [{ id: 'a', label: 'A', sharePercent: 100 }],
    foods: [{ id: 'dry', name: 'Dry', type: 'dry', energyPerUnit: 380, energyUnit: 'kcal/100g', energySource: 'label', completeness: 'complete', lifeStageClaim: 'adult', analysis: dry, note: '' }],
    cats: [cat({ extraKcal: 10 })] };
  const r = calculatePlan(plan, { asOf }).cats[0];
  near(r.nutrition.kcal, r.balanceGramsRounded * 3.8); near(r.nutrition.proteinG, r.balanceGramsRounded * 0.34);
});
test('dates are strict YYYY-MM-DD calendar dates', () => {
  for (const ok of ['2024-02-29', '2026-10-09', '1999-12-31']) assert.ok(isISODate(ok), ok);
  for (const bad of ['2023-02-29', '2026-13-01', '2026-1-01', '2026-10-09T00:00:00Z', ' 2026-10-09', '', null, 20261009]) assert.ok(!isISODate(bad), String(bad));
  assert.equal(daysBetween('2026-03-28', '2026-03-30'), 2);
  assert.equal(todayLocalISO(new Date(2026, 0, 5, 23, 59)), '2026-01-05');
});
test('messages: every locale has the same keys, and every engine code has text', () => {
  assert.deepEqual(Object.keys(messages.de).sort(), Object.keys(messages.en).sort());
  const codes = { warning: ['estimated-energy', 'provisional-target', 'unknown-completeness', 'complementary-balance-food', 'extras-over-10-percent', 'over-budget'], refer: ['neonate', 'end-of-life', 'acute-medical', 'bcs-low', 'mcs-severe', 'rapid-weight-change', 'kitten-not-growing',
    'verified-intake-below-floor', 'kitten-adult-weight-reached'], note: ['kitten-transition', 'kitten-weigh-weekly', 'clamped-high'],
    idealWeight: ['estimate'], icon: [...catIcons],
    missing: ['age', 'neutered', 'bcs', 'mcs', 'litter-size', 'lactation-week'], equation: Object.keys(energyModel.references).filter(id => id !== 'rer' && id !== 'atwater'),
    food: ['assumed-moisture', 'atwater-disagreement', 'label-energy-mismatch'],
    nutrition: ['ok', 'incomplete-data', 'protein-below-minimum', 'protein-below-5g-per-kg-ibw', 'carb-above-diabetic-threshold',
      'growth-claim-missing', 'ckd-protein-vet'],
    action: ['switch-to-maintenance', 'increase', 'decrease', 'hold', 'none', 'refer'], status: ['ok', 'reference-only', 'needs-input', 'refer'] };
  for (const [prefix, list] of Object.entries(codes)) for (const code of list) for (const locale of ['en', 'de'])
    assert.ok(messages[locale][`${prefix}.${code}`]?.length > 0, `${locale} ${prefix}.${code}`);
  assert.match(messages.de['warning.unknown-completeness'], /Alleinfuttermittel/);
});
test('energy model is versioned and every equation has SCIENCE.md references', () => {
  assert.equal(energyModel.version, 2);
  for (const id of ['adult-fediaf', 'weight-loss-aaha', 'adult-gain', 'kitten-nrc', 'kitten-fediaf-band', 'gestation-fediaf', 'lactation-fediaf'])
    assert.ok(energyModel.references[id].length > 0, id);
});

test('an approximate age stored as an estimated birth date keeps ageing (audit B-1)', () => {
  assert.equal(birthDateFromAge(0.33, '2026-11-06'), '2026-07-08'); // 120.53 days round to 121
  assert.equal(birthDateFromAge(2, '2026-11-06'), '2024-11-05');    // 730.5 days round up to 731
  for (const years of [NaN, -1, Infinity, 30.01]) assert.equal(birthDateFromAge(years, '2026-11-06'), null, String(years)); // outside the validator's 0–30
  assert.equal(birthDateFromAge(1, '2028-02-29'), '2027-02-28');    // 365.25 days round up to 366
  // Whole years must keep their stage and completed years: 1 year is not 365 days (11.99 months, a kitten).
  for (const years of [1, 5, 9, 11]) {
    const c = cat({}, { approxAgeYears: null, birthDate: birthDateFromAge(years, '2026-11-06') });
    assert.equal(Math.floor(ageInDays(c.profile, '2026-11-06') / energyModel.units.daysPerYear), years, `${years} years`);
  }
  assert.equal(stageOf(cat({}, { approxAgeYears: null, birthDate: birthDateFromAge(1, '2026-11-06') }), '2026-11-06'), 'adult');
  assert.equal(birthDateFromAge(0, '2026-11-06'), '2026-11-06');
  const kitten = cat({ weightKg: 2.5 }, { approxAgeYears: null, birthDate: birthDateFromAge(0.33, '2026-11-06') });
  assert.equal(stageOf(kitten, '2026-11-06'), 'kitten');
  assert.equal(stageOf(kitten, '2027-11-06'), 'adult');
});
test('messages: numbers written into the texts match the energy model', () => {
  // The increase can be larger than 10 % (it never goes below the floor), so the action texts carry no number; the kcal line does.
  const m = energyModel, t = m.trend, pct = f => Math.round(f * 100);
  const expected = {
    'warning.extras-over-10-percent': [pct(m.allocation.extrasMaxFraction)], 'refer.neonate': [m.age.neonateMaxDays / 7],
    'refer.bcs-low': [m.bcs.referMax], 'refer.verified-intake-below-floor': [pct(m.floor.rerFactor)],
    'refer.rapid-weight-change': [t.rapidChangePercent, -t.rapidLossRatePercent, -t.lossRapidRatePercent, -t.lossRapidChangePercent, t.windowDays / 7],
    'refer.kitten-not-growing': [t.kittenLookbackMinDays / 7, t.kittenLookbackMaxDays / 7],
    'missing.mcs': [m.age.mcsRequiredMinYears], 'note.gain-not-indicated': [m.bcs.gainOnly], 'note.senior-wider-range': [m.age.widerRangeMinYears],
    'note.recently-neutered': [Math.round(m.age.recentNeuterMaxDays / m.units.daysPerMonth), t.weighInRecentlyNeuteredDays / 7],
    'note.kitten-transition': [m.kitten.transitionStartMonths, pct(m.kitten.transitionStartRatio)],
    'food.assumed-moisture': [m.food.assumedDryMoisture], 'food.atwater-disagreement': [pct(m.food.atwaterDisagreementFraction)],
    'food.label-energy-mismatch': [pct(m.food.labelMismatchFraction)],
    'nutrition.protein-below-5g-per-kg-ibw': [m.nutrition.lossProteinGPerKgIdeal], 'nutrition.carb-above-diabetic-threshold': [m.nutrition.diabeticCarbPercentMe],
    'reason.loss-too-fast': [-t.lossTooFastRate], 'reason.slow-recheck-2-weeks': [t.weighInLossDays / 7], 'reason.plateau': [t.plateauMinSpanDays / 7],
    'reason.at-floor': [pct(m.floor.rerFactor)], 'reason.gaining': [t.maintainChangePercent, t.windowDays / 7],
    'reason.losing': [t.maintainChangePercent, t.windowDays / 7], 'reason.ideal-condition-reached': [m.bcs.ideal],
    'reason.gain-too-fast': [t.gainTooFastRate], 'reason.not-gaining': [t.gainStalledMinSpanDays / 7],
    'equation.adult-fediaf': [m.mer.exponent], 'equation.weight-loss-aaha': [m.loss.startFactor],
    'equation.adult-gain': [pct(m.gain.lowFactor - 1), pct(m.gain.highFactor - 1)],
    'equation.gestation-fediaf': [m.gestation.k, m.mer.exponent], 'equation.lactation-fediaf': [m.lactation.k, m.mer.exponent],
    'comparison.below-floor': [pct(m.floor.rerFactor)], 'comparison.differs-over-30-percent': [pct(m.comparison.differsFraction)],
  };
  for (const [key, numbers] of Object.entries(expected)) for (const locale of ['en', 'de']) for (const n of numbers) {
    const text = String(n), written = locale === 'de' ? text.replace('.', ',') : text;
    assert.match(messages[locale][key], new RegExp(`(^|[^\\d.,])${written.replace(/[.,]/g, '\\$&')}(?![\\d])`), `${locale} ${key} should say ${written}`);
  }
  for (const locale of ['en', 'de']) for (const key of ['action.increase', 'action.decrease']) assert.doesNotMatch(messages[locale][key], /\d/);
});
test('trend: an old rapid change keeps its referral, and staleTrendDate names the date it rests on (P-17)', () => {
  const old = cat({ weightLog: [{ id: 'a', date: '2025-01-01', weightKg: 4, bcs: null }, { id: 'b', date: '2025-01-29', weightKg: 4.4, bcs: null }] });
  const e = estimateEnergy(old, asOf), tr = trendFor(old, asOf, e, weightSeries(old, asOf));
  assert.deepEqual(trendStops(old, weightSeries(old, asOf), 'adult'), ['rapid-weight-change'], 'the referral stays');
  assert.equal(staleTrendDate(old, asOf, tr), '2025-01-29');
  // Within the cadence (28 days for this cat) the trend is current; no weigh-ins at all: nothing to date.
  const fresh = cat({ weightLog: [{ id: 'a', date: day(-28), weightKg: 4, bcs: null }] });
  assert.equal(staleTrendDate(fresh, asOf, trendFor(fresh, asOf, estimateEnergy(fresh, asOf), weightSeries(fresh, asOf))), null);
  assert.equal(staleTrendDate(cat(), asOf, trendFor(cat(), asOf, estimateEnergy(cat(), asOf), weightSeries(cat(), asOf))), null);
});
// ---- Safety rules at their exact limits (audit round 3: each of these could be broken without any other test or golden case failing) ----
test('estimator: a chronic condition keeps the equation of a kitten, a pregnant or a nursing cat, as a reference only (ENGINE §3.3)', () => {
  const kitten = estimateEnergy(cat({ weightKg: 2 }, { approxAgeYears: 1 / 3, medical: ['ckd'] }), asOf);
  assert.equal(kitten.status, 'reference-only'); assert.equal(kitten.equation, 'kitten-fediaf-band'); round2(kitten.startKcal, 293.91);
  assert.deepEqual(kitten.notes, ['kitten-adult-weight-unknown', 'kitten-weigh-weekly', 'medical-vet-plan']);
  const queen = { sex: 'female', neutered: 'no', medical: ['ckd'] };
  const pregnant = estimateEnergy(cat({}, { ...queen, reproduction: { status: 'gestation', litterSize: null, lactationWeek: null, preBreedingWeightKg: null } }), asOf);
  assert.equal(pregnant.status, 'reference-only'); assert.equal(pregnant.equation, 'gestation-fediaf'); round2(pregnant.startKcal, 354.41);
  const nursing = estimateEnergy(cat({}, { ...queen, reproduction: { status: 'lactation', litterSize: 3, lactationWeek: 2, preBreedingWeightKg: null } }), asOf);
  assert.equal(nursing.status, 'reference-only'); assert.equal(nursing.equation, 'lactation-fediaf'); round2(nursing.startKcal, 469.15);
});
test('estimator: each acute condition is a referral, each chronic one a reference only', () => {
  const acute = ['hepatic-lipidosis', 'hospitalised', 'not-eating', 'clinical-signs'];
  for (const flag of acute) {
    const e = estimateEnergy(cat({}, { medical: [flag] }), asOf);
    assert.equal(e.status, 'refer', flag); assert.deepEqual(e.reasons, ['acute-medical'], flag); assert.equal(e.startKcal, null, flag);
  }
  for (const flag of ['ckd', 'diabetes', 'hyperthyroid', 'gi', 'pancreatitis', 'urinary', 'cancer', 'other', 'prescription-diet']) {
    const e = estimateEnergy(cat({}, { medical: [flag] }), asOf);
    assert.equal(e.status, 'reference-only', flag); assert.deepEqual(e.reasons, [], flag); assert.ok(e.notes.includes('medical-vet-plan'), flag);
  }
  // An acute condition next to a chronic one still refers.
  assert.equal(estimateEnergy(cat({}, { medical: ['ckd', 'hospitalised'] }), asOf).status, 'refer');
});
test('estimator: the last day as a neonate is day 55; from day 56 a kitten gets the kitten equation', () => {
  const aged = days => estimateEnergy(cat({ weightKg: 0.8 }, { approxAgeYears: null, birthDate: day(-days) }), asOf);
  assert.equal(aged(55).stage, 'neonate'); assert.equal(aged(55).status, 'refer'); assert.deepEqual(aged(55).reasons, ['neonate']);
  assert.equal(aged(56).stage, 'kitten'); assert.equal(aged(56).status, 'ok'); assert.equal(aged(56).equation, 'kitten-fediaf-band'); assert.deepEqual(aged(56).reasons, []);
});
test('estimator: the weight-loss start is never below the floor, also where no intake was measured', () => {
  // With a large ideal weight, 80 % of the smaller of RER and MER falls below 60 % of the RER at ideal weight: the floor is the start.
  const e = estimateEnergy(cat({ weightKg: 14, goal: 'loss' }, { bcs: 7, lifestyle: 'sedentary', idealWeightKg: 12, idealWeightSource: 'veterinarian' }), asOf);
  assert.equal(e.equation, 'weight-loss-aaha'); round2(e.floorKcal, 270.79); near(e.startKcal, e.floorKcal); near(e.lowKcal, e.floorKcal);
  assert.ok(e.highKcal > e.floorKcal);
});
test('estimator: the rules from 12 years apply at exactly 12', () => {
  const twelve = estimateEnergy(cat({}, { approxAgeYears: 12 }), asOf);
  assert.equal(twelve.status, 'needs-input'); assert.deepEqual(twelve.missing, ['mcs']);
  const scored = estimateEnergy(cat({}, { approxAgeYears: 12, mcs: 'normal' }), asOf);
  assert.equal(scored.status, 'ok'); assert.deepEqual(scored.notes, ['senior-wider-range']); near(scored.highKcal, 1.25 * scored.startKcal);
  const eleven = estimateEnergy(cat({}, { approxAgeYears: 11.9 }), asOf);
  assert.equal(eleven.status, 'ok'); assert.deepEqual(eleven.notes, []);
});
test('trend: limits that no other case sits on', () => {
  const log = (...pairs) => pairs.map(([offset, kg], i) => ({ id: `w${i}`, date: day(offset), weightKg: kg, bcs: null }));
  const run = c => {
    const s = weightSeries(c, asOf), stops = trendStops(c, s, stageOf(c, asOf)), e = estimateEnergy(c, asOf, stops);
    return { stops, estimate: e, suggestion: trendFor(c, asOf, e, s).suggestion };
  };
  // The 28-day change is computed from a span of 7 days on: a weekly weigh-in with 5 % more is a rapid change.
  assert.deepEqual(run(cat({ weightKg: 4.2, weightLog: log([-7, 4], [0, 4.2]) })).stops, ['rapid-weight-change']);
  assert.deepEqual(run(cat({ weightKg: 4.2, weightLog: log([-6, 4], [0, 4.2]) })).stops, []);
  // A kitten that has not grown is noticed over 7 to 14 days, 14 included.
  assert.deepEqual(run(cat({ weightKg: 1.5, weightLog: log([-14, 1.5], [0, 1.5]) }, { approxAgeYears: 0.3 })).stops, ['kitten-not-growing']);
  // Losing too fast with a target far below the floor: the increase goes up to the floor, not just 10 % above the target.
  const fast = run(cat({ weightKg: 5.7, goal: 'loss', targetKcal: 100, weightLog: log([-14, 6], [0, 5.7]) }, { bcs: 8 }));
  assert.deepEqual(fast.stops, []); assert.equal(fast.suggestion.action, 'increase'); assert.equal(fast.suggestion.reason, 'loss-too-fast');
  near(fast.suggestion.suggestedKcal, fast.estimate.floorKcal); assert.ok(fast.estimate.floorKcal > 110);
  // A cat that gains slowly (0.5 %/week over three weeks) is on track; "not gaining" is for a rate of 0 or below.
  const slow = run(cat({ weightKg: 4.06, goal: 'gain', weightLog: log([-21, 4], [-14, 4.02], [-7, 4.04], [0, 4.06]) }, { bcs: 4 }));
  assert.equal(slow.suggestion.action, 'none'); assert.equal(slow.suggestion.reason, 'on-track');
  // A cat exactly at its ideal weight has reached it.
  const reached = run(cat({ weightKg: 4.5, goal: 'loss', weightLog: log([-28, 4.5], [-14, 4.5], [0, 4.5]) }, { bcs: 7, idealWeightKg: 4.5, idealWeightSource: 'veterinarian' }));
  assert.equal(reached.suggestion.action, 'switch-to-maintenance'); assert.equal(reached.suggestion.reason, 'ideal-weight-reached');
});
