import type { Cat, EnergyEstimate, ReferCode, Stage, Suggestion, Trend, WeightEntry } from './models.js';
import { daysBetween } from './dates.js';
import { effectiveBcs, isRecentlyNeutered, maintainStartKcal, weightEntriesAsOf } from './estimator.js';
import { model } from './generated/model.js';
const t = model.trend;
/** Weights of 6.0 and 5.7 kg differ by exactly 5 %, but the division gives 4.9999999999999964; a loss of exactly 2 %/week
 * computes as -1.9999999999999927 from 5.1 kg and as -2.0000000000000018 from 3.06 kg. Every limit on the 28-day change and
 * on the weekly rate therefore allows for that rounding, so the same percentage gives the same result at every weight
 * (ENGINE.md §6). `x < limit` is written `!atLeast(x, limit)` and `x > limit` is `!atMost(x, limit)`. */
const CHANGE_TOLERANCE = 1e-9;
const atLeast = (change: number, limit: number): boolean => change >= limit - CHANGE_TOLERANCE;
const atMost = (change: number, limit: number): boolean => change <= limit + CHANGE_TOLERANCE;

export interface WeightSeries {
  entries: WeightEntry[]; latest: WeightEntry | null;
  spanDays: number; ratePercentPerWeek: number | null; change28dPercent: number | null;
}
/** Window, least-squares rate and 28-day change from the entries dated on or before `asOf` (ENGINE.md §6). */
export function weightSeries(cat: Cat, asOf: string): WeightSeries {
  const entries = weightEntriesAsOf(cat, asOf), latest = entries.at(-1) ?? null;
  if (!latest) return { entries, latest, spanDays: 0, ratePercentPerWeek: null, change28dPercent: null };
  const window = entries.filter(e => daysBetween(e.date, latest.date) <= t.windowDays);
  const first = window[0]!, spanDays = daysBetween(first.date, latest.date);
  let ratePercentPerWeek: number | null = null, change28dPercent: number | null = null;
  if (window.length >= 2 && spanDays >= t.rateMinSpanDays) {
    // Weights are taken relative to the first entry: a flat series then has a slope of exactly 0
    // (the mean of 3.7, 3.7, 3.7 is 3.7000000000000006, which would leave a slope of 7e-31 and hide "not gaining").
    const xs = window.map(e => daysBetween(first.date, e.date)), ys = window.map(e => e.weightKg - first.weightKg);
    const mean = (values: number[]) => values.reduce((a, b) => a + b, 0) / values.length;
    const mx = mean(xs), my = mean(ys);
    let sxy = 0, sxx = 0;
    xs.forEach((x, i) => { sxy += (x - mx) * (ys[i]! - my); sxx += (x - mx) * (x - mx); });
    ratePercentPerWeek = sxy / sxx * 7 / (first.weightKg + my) * 100;
  }
  if (window.length >= 2 && spanDays >= t.changeMinSpanDays)
    change28dPercent = (latest.weightKg - first.weightKg) / first.weightKg * 100;
  return { entries, latest, spanDays, ratePercentPerWeek, change28dPercent };
}
/** Trend stops that feed into `estimate.reasons`. */
export function trendStops(cat: Cat, series: WeightSeries, stage: Stage | null): ReferCode[] {
  const stops: ReferCode[] = [], rate = series.ratePercentPerWeek, change = series.change28dPercent;
  // Growth, pregnancy and lactation change weight by design; the rapid-change stop is for unintended change only (SCIENCE.md §12.6).
  const growing = stage === 'kitten' || stage === 'gestation' || stage === 'lactation';
  // On a weight-loss plan, loss itself is intended; only a gain or a loss that is too fast stops the plan (D5).
  const rapid = cat.goal === 'loss'
    ? (change !== null && (atLeast(change, t.rapidChangePercent) || atMost(change, t.lossRapidChangePercent))) || (rate !== null && !atLeast(rate, t.lossRapidRatePercent))
    : (change !== null && atLeast(Math.abs(change), t.rapidChangePercent)) || (rate !== null && !atLeast(rate, t.rapidLossRatePercent));
  if (!growing && rapid) stops.push('rapid-weight-change');
  const latest = series.latest;
  if (stage === 'kitten' && latest) {
    const earlier = series.entries.filter(e => {
      const days = daysBetween(e.date, latest.date);
      return days >= t.kittenLookbackMinDays && days <= t.kittenLookbackMaxDays;
    }).at(-1);
    if (earlier && latest.weightKg <= earlier.weightKg) stops.push('kitten-not-growing');
  }
  return stops;
}
function suggest(cat: Cat, asOf: string, estimate: EnergyEstimate, series: WeightSeries): Suggestion | null {
  const rate = series.ratePercentPerWeek, floor = estimate.floorKcal ?? 0, target = cat.targetKcal;
  // Suggestions are defined for adult and senior plans only; kittens grow and queens are reference-only.
  if (estimate.status !== 'ok' || rate === null || (estimate.stage !== 'adult' && estimate.stage !== 'senior')) return null;
  const increase = Math.max(target * t.increaseFactor, floor), decrease = target * t.decreaseFactor;
  // A floor must never turn a requested reduction into an increase (or an unchanged target).
  const reduce = (reason: Suggestion['reason']): Suggestion => decrease < floor
    ? { action: 'refer', reason: 'at-floor', suggestedKcal: null }
    : { action: 'decrease', reason, suggestedKcal: decrease };
  if (cat.goal === 'loss') {
    const ibw = estimate.idealWeight?.kg ?? cat.weightKg; // unreachable fallback: an adult or senior with status ok always has an ideal weight
    if (series.latest!.weightKg <= ibw)
      return { action: 'switch-to-maintenance', reason: 'ideal-weight-reached', suggestedKcal: maintainStartKcal(cat, ibw, floor).kcal };
    if (!atLeast(rate, t.lossTooFastRate)) return { action: 'increase', reason: 'loss-too-fast', suggestedKcal: increase };
    if (atMost(rate, t.lossOnTrackSlowestRate)) return { action: 'none', reason: 'on-track', suggestedKcal: null };
    if (atMost(rate, t.lossSlowRate) || series.spanDays < t.plateauMinSpanDays) return { action: 'hold', reason: 'slow-recheck-2-weeks', suggestedKcal: null };
    return reduce('plateau');
  }
  if (cat.goal === 'maintain') {
    const change = series.change28dPercent!;
    if (atLeast(change, t.maintainChangePercent)) return reduce('gaining');
    if (atMost(change, -t.maintainChangePercent)) return { action: 'increase', reason: 'losing', suggestedKcal: increase };
    return { action: 'none', reason: 'stable', suggestedKcal: null };
  }
  const bcs = effectiveBcs(cat, asOf);
  if (bcs !== null && bcs >= model.bcs.ideal) return { action: 'switch-to-maintenance', reason: 'ideal-condition-reached', suggestedKcal: null };
  if (!atMost(rate, t.gainTooFastRate)) return reduce('gain-too-fast');
  // A series that rises and falls back has a slope of exactly 0 on paper and of 1e-15 in floating point.
  if (atMost(rate, t.gainStalledRate) && series.spanDays >= t.gainStalledMinSpanDays) return { action: 'increase', reason: 'not-gaining', suggestedKcal: increase };
  return { action: 'none', reason: 'on-track', suggestedKcal: null };
}
/** The latest weigh-in's date when it is older than the weigh-in cadence: the trend (and a trend referral) then rests on old data. */
export function staleTrendDate(cat: Cat, asOf: string, trend: Trend): string | null {
  const latest = weightEntriesAsOf(cat, asOf).at(-1);
  return latest && daysBetween(latest.date, asOf) > trend.nextWeighInDays ? latest.date : null;
}
export function trendFor(cat: Cat, asOf: string, estimate: EnergyEstimate, series: WeightSeries): Trend {
  return {
    entries: series.entries.length, latestKg: series.latest?.weightKg ?? null,
    ratePercentPerWeek: series.ratePercentPerWeek, change28dPercent: series.change28dPercent,
    suggestion: suggest(cat, asOf, estimate, series),
    // The default cadence (every 4 weeks) must fit inside the inclusive 28-day window (D8), or a maintenance cat never gets a trend.
    nextWeighInDays: estimate.stage === 'kitten' ? t.weighInKittenDays : cat.goal === 'loss' ? t.weighInLossDays
      : cat.goal === 'gain' ? t.weighInGainDays
      : isRecentlyNeutered(cat.profile, asOf) ? t.weighInRecentlyNeuteredDays : t.weighInOtherDays,
  };
}
