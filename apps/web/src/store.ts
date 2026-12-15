import { parsePlan, parsePlanJSON, planToJSON, roundToEditorPrecision, sampleAsOf, isUntouchedSample, type Plan } from '../../../packages/core/src/index.js';
const KEY = 'purrtion.plan.v2';
/** Read only as a fallback and migrated in memory; it is never written or deleted (ENGINE.md §9). */
const LEGACY_KEY = 'purrtion.plan.v1';
type StoreNotice = '' | 'storage-unavailable' | 'saved-unreadable' | 'save-failed' | 'external-conflict' | 'save-conflict' | 'external-unreadable';
/**
 * Result of a change made in another tab: reloaded into memory, kept because of unsaved edits (conflict), unreadable, or ignored.
 * `cleared`: a state and its notice ended without a new plan to show (storage now holds exactly the plan in memory, or the
 * unreadable data was removed from storage); a dirty form stays as it is.
 */
type ExternalResult = 'ignored' | 'reloaded' | 'conflict' | 'unreadable' | 'cleared';
/** Local-only persistence. Invalid saved data is never silently overwritten. */
export class PlanStore {
  plan: Plan;
  /** The example household as shipped (dates as of SAMPLE_AS_OF). */
  private readonly shippedSample: Plan;
  /** A persistent condition the UI must show; translated by the UI (`store.<notice>`). */
  notice: StoreNotice = '';
  recoveryMode = false;
  /**
   * The plan in memory holds a commit that did not reach storage (recovery mode, a refused save or a failed write): closing the tab
   * loses it. Such a commit (a new cat, a removal, a saved form) exists only in memory and is kept until it is saved or explicitly
   * discarded: another tab's save does not replace it (see `external`).
   */
  unsaved = false;
  private damagedData: string | null = null;
  /** The stored text this tab last read or wrote. A different text at save time means another tab saved and this one missed the event. */
  private lastSeen: string | null = null;
  /** `today` gives today's date; the example household is then dated relative to it (see `sampleAsOf`). Without it the shipped dates stay. */
  constructor(sample: Plan, private readonly today?: () => string) {
    this.shippedSample = parsePlan(sample); this.plan = this.sample;
    this.reload();
  }
  /** The example household, for a first visit and for "Reset to the sample plan". */
  get sample(): Plan { return this.today ? sampleAsOf(this.shippedSample, this.today()) : parsePlan(this.shippedSample); }
  /**
   * Re-reads the saved plan with the constructor's semantics: nothing saved gives the sample, unreadable data enters recovery mode,
   * unavailable storage leaves the in-memory plan as it is and returns false. Used when edits are discarded after a cross-tab conflict.
   */
  reload(): boolean {
    let saved: string | null;
    try { this.lastSeen = localStorage.getItem(KEY); saved = this.lastSeen ?? localStorage.getItem(LEGACY_KEY); }
    catch { this.notice = 'storage-unavailable'; return false; }
    this.plan = this.sample; this.recoveryMode = false; this.damagedData = null; this.notice = ''; this.unsaved = false;
    if (saved === null) return true;
    try { this.plan = roundToEditorPrecision(parsePlanJSON(saved)); } // older saves may hold more decimals than the fields accept
    catch { this.damagedData = saved; this.recoveryMode = true; this.notice = 'saved-unreadable'; }
    return true;
  }
  /** Whether stored text is the example household with nothing changed, whichever day it was loaded on. */
  private isSample(stored: string): boolean {
    try { return isUntouchedSample(parsePlanJSON(stored), this.shippedSample); } catch { return false; }
  }
  private isReadable(stored: string): boolean {
    try { parsePlanJSON(stored); return true; } catch { return false; }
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
        // `unsaved` is set, so a different readable plan from the other tab comes back as a conflict with the `save-conflict` notice.
        const result = this.external(KEY, localStorage.getItem(KEY), true);
        if (result === 'cleared') return true; // the other tab stored exactly this plan: it is saved
        if (result !== 'ignored') return false;
      }
      const text = planToJSON(next);
      // An explicit replace keeps what it replaces. Unreadable data and a readable plan use separate keys, so a later import never erases the only copy of damaged data.
      let backupKey: string | null = null, backupBefore: string | null = null;
      if (replaceDamaged) {
        // What storage holds now, not this tab's view of it: another tab may have saved while the confirm dialog was open, and its
        // event is still waiting. The copy in memory counts only when storage no longer holds anything.
        const old = localStorage.getItem(KEY) ?? this.damagedData;
        // Not worth keeping, because it would push out the user's own plan: the untouched sample (e.g. right after a reset),
        // and a plan identical to the new one (the same file imported twice).
        if (old !== null && old !== text && !this.isSample(old)) {
          backupKey = `${KEY}.${this.isReadable(old) ? 'previous' : 'recovery'}`;
          backupBefore = localStorage.getItem(backupKey);
          localStorage.setItem(backupKey, old);
        }
      }
      try { localStorage.setItem(KEY, text); }
      catch (error) {
        // Nothing was replaced, so the earlier backup must not be lost to a copy of the plan that is still stored.
        if (backupKey !== null) try { if (backupBefore === null) localStorage.removeItem(backupKey); else localStorage.setItem(backupKey, backupBefore); } catch { /* storage is failing; nothing more can be done */ }
        throw error;
      }
      this.lastSeen = text;
      this.recoveryMode = false; this.damagedData = null; this.notice = ''; this.unsaved = false;
      return true;
    } catch { this.notice = 'save-failed'; return false; }
  }
  /**
   * Handles a plan that another tab stored. With no unsaved form (`dirty` false) the plan is reloaded.
   * With unsaved edits the in-memory plan is kept and a conflict notice is raised: saving overwrites the other tab's change.
   * A commit that did not reach storage (`unsaved`) counts as unsaved edits even though its form is no longer dirty: it exists
   * only in memory, whatever kept it from storage (a refused save, recovery mode, a failed write) and whatever notice is showing.
   * Unreadable data written elsewhere enters recovery mode, so it is not overwritten silently either.
   */
  external(key: string | null, newValue: string | null, dirty: boolean): ExternalResult {
    if (key !== KEY) return 'ignored';
    this.lastSeen = newValue;
    if (newValue === null) {
      if (!this.recoveryMode) return 'ignored';
      // The unreadable data is gone from storage (removed with the browser's tools), so a save can no longer overwrite it:
      // recovery mode ends. The copy in memory is dropped too and not written back: whoever cleared the storage meant to.
      // Commits made during recovery mode are still only in memory; the next save stores them.
      this.recoveryMode = false; this.damagedData = null; this.notice = this.unsaved ? 'save-failed' : '';
      return 'cleared';
    }
    let next: Plan;
    try { next = roundToEditorPrecision(parsePlanJSON(newValue)); } // as on load, so the comparison below uses the same values
    catch { this.damagedData = newValue; this.recoveryMode = true; this.notice = 'external-unreadable'; return 'unreadable'; }
    const wasRecovery = this.recoveryMode;
    this.recoveryMode = false; this.damagedData = null; // storage holds a readable plan again; with a dirty form, Save may now overwrite it as the notice says
    if (planToJSON(next) === planToJSON(this.plan)) {
      if (!wasRecovery && !this.unsaved) return 'ignored';
      // Storage now holds exactly the plan in memory: nothing is unsaved any more (the other tab made the same change), and recovery mode is over.
      this.unsaved = false; this.notice = '';
      return dirty ? 'cleared' : 'reloaded'; // without a dirty form the page is drawn again; with one, only the notice goes
    }
    if (this.unsaved) { this.notice = 'save-conflict'; return 'conflict'; }
    if (dirty) { this.notice = 'external-conflict'; return 'conflict'; }
    this.plan = next;
    if (this.notice === 'external-conflict' || this.notice === 'external-unreadable' || this.notice === 'saved-unreadable') this.notice = '';
    return 'reloaded';
  }
  /**
   * Handles a `storage` event. It acts on what storage holds now, not on the value the event carries: an event queued while this
   * tab was writing (an import or a reset behind its confirm dialog) carries an older value, and taking it would show a plan that
   * is not the stored one. A `null` key means the whole storage was cleared.
   */
  storageEvent(key: string | null, dirty: boolean): ExternalResult {
    return key === KEY || key === null ? this.checkMissed(dirty) : 'ignored';
  }
  /** Also for a page restored from the back/forward cache, which gets no `storage` events: acts on what storage holds now if this tab has not seen it. */
  checkMissed(dirty: boolean): ExternalResult {
    let stored: string | null;
    try { stored = localStorage.getItem(KEY); } catch { return 'ignored'; }
    return stored === this.lastSeen ? 'ignored' : this.external(KEY, stored, dirty);
  }
  /**
   * Throwing away unsaved edits after another tab saved: show that tab's plan. Returns whether it reloaded.
   * A commit that did not reach storage (`unsaved`) is dropped only by an explicit Discard, not by leaving the page.
   */
  discardEdits(explicit = false): boolean {
    if (this.notice !== 'external-conflict' && !(explicit && this.unsaved)) return false;
    return this.reload(); // false when storage cannot be read: the plan in memory is then all there is, and it stays
  }
  damagedJSON(): string | null { return this.damagedData; }
  /** Text kept by an explicit replace (import, reset): `recovery` for unreadable data, `previous` for the readable plan before it. */
  backupJSON(kind: 'recovery' | 'previous'): string | null { try { return localStorage.getItem(`${KEY}.${kind}`); } catch { return null; } }
}
