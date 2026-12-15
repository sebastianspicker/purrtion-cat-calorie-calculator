import { parsePlan, parsePlanJSON, planToJSON, roundToEditorPrecision, sampleAsOf, isUntouchedSample, type Plan } from '../../../packages/core/src/index.js';
const KEY = 'purrtion.plan.v2';
/** Read only as a fallback and migrated in memory; it is never written or deleted (ENGINE.md §9). */
const LEGACY_KEY = 'purrtion.plan.v1';
type StoreNotice = '' | 'storage-unavailable' | 'saved-unreadable' | 'save-failed' | 'external-conflict' | 'save-conflict' | 'external-unreadable';
/** Result of a change made in another tab: reloaded into memory, kept because a form is dirty, or ignored. */
type ExternalResult = 'ignored' | 'reloaded' | 'conflict' | 'unreadable';
/** Local-only persistence. Invalid saved data is never silently overwritten. */
export class PlanStore {
  plan: Plan;
  /** The example household as shipped (dates as of SAMPLE_AS_OF). */
  private readonly shippedSample: Plan;
  /** A persistent condition the UI must show; translated by the UI (`store.<notice>`). */
  notice: StoreNotice = '';
  recoveryMode = false;
  /** The plan in memory holds a commit that did not reach storage (recovery mode or a failed write): closing the tab loses it. */
  unsaved = false;
  private damagedData: string | null = null;
  /** The stored text this tab last read or wrote. A different text at save time means another tab saved and this one missed the event. */
  private lastSeen: string | null = null;
  /** A save was refused because another tab had saved (`save-conflict`): the change exists only in memory until it is saved or discarded. */
  private refused = false;
  /** `today` gives today's date; the example household is then dated relative to it (see `sampleAsOf`). Without it the shipped dates stay. */
  constructor(sample: Plan, private readonly today?: () => string) {
    this.shippedSample = parsePlan(sample); this.plan = this.sample;
    this.reload();
  }
  /** The example household, for a first visit and for "Reset to the sample plan". */
  get sample(): Plan { return this.today ? sampleAsOf(this.shippedSample, this.today()) : parsePlan(this.shippedSample); }
  /**
   * Re-reads the saved plan with the constructor's semantics: nothing saved gives the sample, unreadable data enters recovery mode,
   * unavailable storage leaves the in-memory plan as it is. Used when edits are discarded after a cross-tab conflict.
   */
  reload(): void {
    let saved: string | null;
    try { this.lastSeen = localStorage.getItem(KEY); saved = this.lastSeen ?? localStorage.getItem(LEGACY_KEY); }
    catch { this.notice = 'storage-unavailable'; return; }
    this.plan = this.sample; this.recoveryMode = false; this.damagedData = null; this.notice = ''; this.unsaved = false; this.refused = false;
    if (saved === null) return;
    try { this.plan = roundToEditorPrecision(parsePlanJSON(saved)); } // older saves may hold more decimals than the fields accept
    catch { this.damagedData = saved; this.recoveryMode = true; this.notice = 'saved-unreadable'; }
  }
  /** Whether stored text is the example household with nothing changed, whichever day it was loaded on. */
  private isSample(stored: string): boolean {
    try { return isUntouchedSample(parsePlanJSON(stored), this.shippedSample); } catch { return false; }
  }
  /** Validates and keeps the plan in memory; returns whether it was also persisted (false: recovery mode or a failed write, see `notice`). */
  commit(candidate: Plan, replaceDamaged = false): boolean {
    const next = parsePlan(candidate);
    this.plan = next; this.unsaved = true;
    if (this.recoveryMode && !replaceDamaged) return false;
    try {
      // A missed storage event (a page restored from the back/forward cache gets none): refuse this save and say so; saving again overwrites.
      // Its own notice, because `discardEdits` would throw the refused change (a new cat, a removal) away on the next navigation.
      if (!replaceDamaged && localStorage.getItem(KEY) !== this.lastSeen) {
        const result = this.external(KEY, localStorage.getItem(KEY), true);
        if (result === 'conflict') { this.notice = 'save-conflict'; this.refused = true; }
        if (result !== 'ignored') return false;
      }
      const text = planToJSON(next);
      // An explicit replace keeps what it replaces. Unreadable data and a readable plan use separate keys, so a later import never erases the only copy of damaged data.
      if (replaceDamaged) {
        const old = this.damagedData ?? localStorage.getItem(KEY);
        // Not worth keeping, because it would push out the user's own plan: the untouched sample (e.g. right after a reset),
        // and a plan identical to the new one (the same file imported twice).
        if (old !== null && old !== text && !this.isSample(old)) localStorage.setItem(`${KEY}.${this.damagedData !== null ? 'recovery' : 'previous'}`, old);
      }
      localStorage.setItem(KEY, text); this.lastSeen = text;
      this.recoveryMode = false; this.damagedData = null; this.notice = ''; this.unsaved = false; this.refused = false;
      return true;
    } catch { this.notice = 'save-failed'; return false; }
  }
  /**
   * Handles a `storage` event from another tab. With no unsaved form (`dirty` false) the plan is reloaded.
   * With unsaved edits the in-memory plan is kept and a conflict notice is raised: saving overwrites the other tab's change.
   * A save this tab refused earlier (`refused`) counts as unsaved edits even though its form is no longer dirty: the refused
   * change (a new cat, a removal) exists only in memory, and the notice promises that it is kept. That holds whatever notice
   * is showing by now (unreadable data written elsewhere, or a failed write, may have replaced it).
   * Unreadable data written elsewhere enters recovery mode, so it is not overwritten silently either.
   */
  external(key: string | null, newValue: string | null, dirty: boolean): ExternalResult {
    if (key !== KEY) return 'ignored';
    this.lastSeen = newValue;
    if (newValue === null) return 'ignored';
    let next: Plan;
    try { next = roundToEditorPrecision(parsePlanJSON(newValue)); } // as on load, so the comparison below uses the same values
    catch { this.damagedData = newValue; this.recoveryMode = true; this.notice = 'external-unreadable'; return 'unreadable'; }
    if (!this.recoveryMode && planToJSON(next) === planToJSON(this.plan)) return 'ignored'; // in recovery mode a readable save must still end it
    this.recoveryMode = false; this.damagedData = null; // storage holds a readable plan again; with a dirty form, Save may now overwrite it as the notice says
    if (this.refused) { this.notice = 'save-conflict'; return 'conflict'; }
    if (dirty) { this.notice = 'external-conflict'; return 'conflict'; }
    this.plan = next; this.unsaved = false;
    if (this.notice === 'external-conflict' || this.notice === 'external-unreadable' || this.notice === 'saved-unreadable' || this.notice === 'save-failed') this.notice = '';
    return 'reloaded';
  }
  /** For a page restored from the back/forward cache, which gets no `storage` events: acts on what storage holds now if this tab has not seen it. */
  checkMissed(dirty: boolean): ExternalResult {
    let stored: string | null;
    try { stored = localStorage.getItem(KEY); } catch { return 'ignored'; }
    return stored === this.lastSeen ? 'ignored' : this.external(KEY, stored, dirty);
  }
  /**
   * Throwing away unsaved edits after another tab saved: show that tab's plan. Returns whether it reloaded.
   * A refused save (`save-conflict`) is dropped only by an explicit Discard, not by leaving the page.
   */
  discardEdits(explicit = false): boolean {
    if (this.notice !== 'external-conflict' && !(explicit && this.refused)) return false;
    this.reload(); return true;
  }
  damagedJSON(): string | null { return this.damagedData; }
  /** Text kept by an explicit replace (import, reset): `recovery` for unreadable data, `previous` for the readable plan before it. */
  backupJSON(kind: 'recovery' | 'previous'): string | null { try { return localStorage.getItem(`${KEY}.${kind}`); } catch { return null; } }
}
