import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { calculatePlan } from '../../../dist/web/packages/core/src/index.js';
import { explain } from '../../../dist/web/apps/web/src/formulas.js';
import { setLocale, t } from '../../../dist/web/apps/web/src/i18n.js';
const cases = JSON.parse(readFileSync(new URL('../../../shared/golden-cases.json', import.meta.url), 'utf8'));

// explain() re-derives the start the estimator used and adds a "clamped" line when its own value differs from startKcal.
// That line must appear exactly when the engine clamped, so an engine change explain() does not mirror fails here.
test('"Why this number" re-derives the engine start for every golden case', () => {
  setLocale('en');
  const equations = new Set();
  for (const c of cases) {
    const result = calculatePlan(c.plan, { asOf: c.asOf });
    for (const r of result.cats) {
      const e = r.estimate; if (e.startKcal === null) continue;
      equations.add(e.equation);
      const cat = c.plan.cats.find(x => x.id === r.id);
      const clampedLine = explain(cat, e, c.asOf).some(line => line.caption === t('why.clamped'));
      const engineClamped = e.notes.includes('clamped-high') || (e.floorKcal !== null && Math.abs(e.startKcal - e.floorKcal) < 1e-9);
      assert.equal(clampedLine, engineClamped, `${c.name}: explain() disagrees with startKcal ${e.startKcal} (${e.equation})`);
    }
  }
  for (const equation of ['adult-fediaf', 'adult-gain', 'weight-loss-aaha', 'kitten-nrc', 'kitten-fediaf-band'])
    assert.ok(equations.has(equation), `no golden case uses ${equation}`);
});
