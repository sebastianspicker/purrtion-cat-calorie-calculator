import type { Plan } from './models.js';
import { addDays, daysBetween } from './dates.js';
import { planToJSON } from './export.js';

/** The day the example household (shared/default-plan.json) was written for: its ages and weigh-ins are right on that date. */
export const SAMPLE_AS_OF = '2026-10-09';
/** `plan` with every birth, neutering and weigh-in date moved by `days`. Swift: `Plan.shiftingDates(by:)`. */
export function shiftPlanDates(plan: Plan, days: number): Plan {
  const move = (date: string | null) => date === null ? null : addDays(date, days);
  return { ...plan, cats: plan.cats.map(c => ({ ...c,
    weightLog: c.weightLog.map(e => ({ ...e, date: addDays(e.date, days) })),
    profile: { ...c.profile, birthDate: move(c.profile.birthDate), neuteredDate: move(c.profile.neuteredDate) } })) };
}
/**
 * The example household as it should look on `today`: its dates sit relative to `today` as the file's sit relative to SAMPLE_AS_OF,
 * so the kitten is still four months old and the last weigh-in is from today. Without this the first thing a new user sees is a
 * stale-trend warning. Once saved, the plan ages like any other. Swift: `PlanCodec.sample(asOf:)`.
 */
export const sampleAsOf = (sample: Plan, today: string): Plan => shiftPlanDates(sample, daysBetween(SAMPLE_AS_OF, today));
/** Whether `plan` is the example household with nothing changed, whichever day it was loaded on. */
export function isUntouchedSample(plan: Plan, sample: Plan): boolean {
  const firstDate = (p: Plan) => p.cats.flatMap(c => [c.profile.birthDate, c.profile.neuteredDate, ...c.weightLog.map(e => e.date)]).find(d => d !== null) ?? null;
  const anchor = firstDate(sample), date = firstDate(plan);
  try { return planToJSON(anchor && date ? shiftPlanDates(plan, daysBetween(date, anchor)) : plan) === planToJSON(sample); }
  catch { return false; } // shifted out of the valid date range: not the sample
}
