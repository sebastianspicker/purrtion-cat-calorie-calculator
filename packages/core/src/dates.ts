/** Calendar dates are strict `YYYY-MM-DD` strings, parsed as UTC midnight (ENGINE.md §2). */
import { model } from './generated/model.js';
const MS_PER_DAY = 86_400_000;
export function isISODate(value: unknown): value is string {
  if (typeof value !== 'string' || !/^\d{4}-\d{2}-\d{2}$/.test(value)) return false;
  const [y, m, d] = value.split('-').map(Number) as [number, number, number];
  const date = new Date(Date.UTC(y, m - 1, d));
  return date.getUTCFullYear() === y && date.getUTCMonth() === m - 1 && date.getUTCDate() === d;
}
function parseISODate(value: string): number {
  if (!isISODate(value)) throw new RangeError(`Expected a valid YYYY-MM-DD date, got ${JSON.stringify(value)}`);
  return Date.parse(`${value}T00:00:00Z`);
}
/** days(a, b) = (b − a) / 86 400 000 */
export function daysBetween(from: string, to: string): number {
  return (parseISODate(to) - parseISODate(from)) / MS_PER_DAY;
}
/** The date `days` after `date` (before it when `days` is negative). */
export function addDays(date: string, days: number): string {
  return new Date(parseISODate(date) + days * MS_PER_DAY).toISOString().slice(0, 10);
}
/** Today's date in the user's local time zone; the UI passes this as `asOf`. */
export function todayLocalISO(now: Date = new Date()): string {
  const pad = (n: number) => String(n).padStart(2, '0');
  return `${now.getFullYear()}-${pad(now.getMonth() + 1)}-${pad(now.getDate())}`;
}
/** The estimated birth date of a cat that is `years` old on `asOf`. The apps store an approximate age this way so it keeps growing (ENGINE.md §1).
 * Days round up, so the age on `asOf` is never below the entered one (1 year must not become 365 days, which the engine reads as 11.99 months). */
export function birthDateFromAge(years: number, asOf: string): string | null {
  if (!(years >= 0 && years <= 30)) return null; // the validator's approxAgeYears range; also rejects NaN
  return addDays(asOf, -Math.ceil(years * model.units.daysPerYear));
}
