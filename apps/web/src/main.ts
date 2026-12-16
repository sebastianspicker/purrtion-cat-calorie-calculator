import { parsePlanJSON, planFileText, planToJSON, planToCSV, todayLocalISO, roundToEditorPrecision, MAX_IMPORT_BYTES, energyModel } from '../../../packages/core/src/index.js';
import { h, button, full, download, errorText, notice, type NoticeKind } from './dom.js';
import { PlanStore } from './store.js';
import { t, initLocale, setLocale, getLocale, type UiKey } from './i18n.js';
import type { Page, AppContext } from './context.js';
import { household } from './pages/household.js';
import { catPage, addCatDialog } from './pages/cat.js';
import { foodsPage } from './pages/foods.js';
import { methodPage } from './pages/method.js';
import { openWizard } from './wizard.js';
import { avatar, wizardHat } from './mascot.js';
import { s } from './dom.js';
import { buildInfo, reportUrl } from './build-info.js';

const THEME_KEY = 'purrtion.theme';
type Theme = 'system' | 'light' | 'dark';
function savedTheme(): Theme {
  try { const v = localStorage.getItem(THEME_KEY); return v === 'light' || v === 'dark' ? v : 'system'; } catch { return 'system'; }
}
function applyTheme(theme: Theme): void {
  if (theme === 'system') document.documentElement.removeAttribute('data-theme');
  else document.documentElement.dataset.theme = theme;
}

async function boot(): Promise<void> {
  initLocale();
  document.documentElement.lang = getLocale(); // before anything can fail: the failure screen is in this language too
  // Kept in memory too, so the choice survives a re-render when storage is blocked.
  let theme = savedTheme();
  applyTheme(theme);
  const root = document.querySelector<HTMLElement>('#app')!;
  const response = await fetch(new URL('../../../shared/default-plan.json', import.meta.url));
  if (!response.ok) throw new Error(t('boot.sampleMissing'));
  const store = new PlanStore(parsePlanJSON(await response.text()), todayLocalISO);
  let page: Page = { kind: 'household' };
  let flash: { text: string; kind: NoticeKind } | null = null;
  let hatOn = false; const brandClicks: number[] = [];
  let renderTurn = 0;
  const notices = h('div', { id: 'app-notices', 'aria-live': 'polite' });
  const isDirty = () => Boolean(root.querySelector('form[data-dirty="true"]'));
  window.addEventListener('beforeunload', event => { if (isDirty() || store.unsaved || document.querySelector('dialog[open]')) { event.preventDefault(); event.returnValue = ''; } });
  // Discarding after another tab saved shows that tab's plan at once, so no stale form or missing banner survives behind a dialog.
  function canLeave(): boolean { const ok = !isDirty() || confirm(t('app.discardConfirm')); if (ok && store.discardEdits()) render(); return ok; }
  function navigate(next: Page): void { if (canLeave()) { page = next; render(); document.querySelector<HTMLElement>('#main-content')?.focus(); window.scrollTo(0, 0); } }
  const ctx: AppContext = { store, navigate, render, notify: (text, kind) => { flash = { text, kind }; } };
  async function importFile(): Promise<void> {
    const input = h('input', { type: 'file', accept: '.json,application/json' });
    input.addEventListener('change', async () => {
      const file = input.files?.[0]; if (!file) return;
      try {
        if (file.size > MAX_IMPORT_BYTES) throw new Error(t('import.tooLarge'));
        const next = roundToEditorPrecision(parsePlanJSON(planFileText(await file.arrayBuffer())));
        if (!confirm(next.cats.length === 1 ? t('import.confirmOne', { name: next.name }) : t('import.confirm', { name: next.name, count: String(next.cats.length) }))) return;
        if (store.commit(next, true)) ctx.notify(t('import.done', { name: next.name }), 'success');
        page = { kind: 'household' }; render();
      } catch (error) {
        // Report a rejected import without discarding unsaved editor fields; the next render clears it.
        root.querySelector('#import-error')?.replaceChildren(notice(errorText(error), 'error', t('import.failed')));
      }
    }); input.click();
  }
  function nav(label: string | Node, target: Page, active: boolean, name?: string): HTMLElement {
    const b = h('button', { type: 'button', class: `nav-link ${active ? 'active' : ''}` }, label);
    if (name) b.setAttribute('aria-label', name);
    b.addEventListener('click', () => navigate(target));
    if (active) b.setAttribute('aria-current', 'page'); return b;
  }
  function brandMark(): HTMLElement {
    const mark = h('button', { type: 'button', class: 'brand-mark', 'aria-label': t('brand.markLabel') },
      h('img', { src: './assets/purrtion-mark.svg', alt: '', width: 44, height: 44 }),
      hatOn ? s('svg', { class: 'brand-hat', viewBox: '0 -2 64 30', 'aria-hidden': 'true', focusable: 'false' }, wizardHat()) : null);
    // Easter egg: five clicks within three seconds put the wizard hat on and open the guided setup.
    mark.addEventListener('click', () => {
      const now = Date.now(); brandClicks.push(now);
      while (brandClicks.length && now - brandClicks[0]! > 3000) brandClicks.shift();
      if (brandClicks.length >= 5) { brandClicks.length = 0; if (store.plan.cats.length < energyModel.limits.cats && canLeave()) { hatOn = true; render(); openWizard(ctx); } }
      else if (page.kind !== 'household' && brandClicks.length === 1) navigate({ kind: 'household' });
    });
    return mark;
  }
  function render(): void {
    if (page.kind === 'cat' && !store.plan.cats.some(c => c.id === (page as { kind: 'cat'; id: string }).id)) page = { kind: 'household' };
    document.documentElement.lang = getLocale();
    // The household view carries the full title; the other views name themselves, so browser tabs can be told apart.
    const view = page.kind === 'cat' ? store.plan.cats.find(c => c.id === (page as { kind: 'cat'; id: string }).id)!.name
      : page.kind === 'foods' ? t('nav.foods') : page.kind === 'method' ? t('nav.method') : null;
    document.title = view === null ? t('app.title') : `${view} – Purrtion`;
    document.querySelector('.skip-link')!.textContent = t('app.skip');
    const locale = getLocale();
    const languages = h('div', { class: 'switcher', role: 'group', 'aria-label': t('app.language') },
      ...(['en', 'de'] as const).map(code => {
        const b = button(code === 'en' ? 'English' : 'Deutsch', () => { if (code !== getLocale() && canLeave()) { setLocale(code); render(); } }, `switch ${code === locale ? 'active' : ''}`);
        b.setAttribute('lang', code); b.setAttribute('aria-pressed', String(code === locale)); return b;
      }));
    const themes = h('label', { class: 'theme-select' }, h('span', null, t('app.theme')),
      h('select', { name: 'app-theme' }, ...(['system', 'light', 'dark'] as const).map(v => h('option', { value: v, selected: v === theme }, t(`theme.${v}` as UiKey)))));
    themes.querySelector('select')!.addEventListener('change', event => {
      const value = theme = (event.currentTarget as HTMLSelectElement).value as Theme;
      try { if (value === 'system') localStorage.removeItem(THEME_KEY); else localStorage.setItem(THEME_KEY, value); } catch { /* in-memory only */ }
      applyTheme(value);
    });
    const sidebar = h('aside', { class: 'sidebar no-print' },
      h('div', { class: 'brand' }, brandMark(), h('div', null, h('strong', { class: 'wordmark' }, 'Purrtion'), h('small', null, t('brand.tagline')))),
      h('nav', { 'aria-label': t('nav.label') }, nav(t('nav.plan'), { kind: 'household' }, page.kind === 'household'),
        nav(t('nav.foods'), { kind: 'foods' }, page.kind === 'foods'), nav(t('nav.method'), { kind: 'method' }, page.kind === 'method'),
        h('h2', { class: 'nav-section-label' }, t('nav.cats')),
        ...store.plan.cats.map(c => nav(h('span', { class: 'nav-cat' }, avatar(c.id, 22, c.icon), h('span', null, c.name)), { kind: 'cat', id: c.id }, page.kind === 'cat' && page.id === c.id, c.name)),
        ...[button(t('nav.addCat'), () => { if (canLeave()) openWizard(ctx); }, 'nav-link add-cat'),
          button(t('nav.quickAdd'), () => { if (canLeave()) addCatDialog(ctx); }, 'nav-link quick-add')].map(b => full(b, store.plan.cats.length, energyModel.limits.cats, 'cat.max'))),
      h('div', { class: 'sidebar-settings' }, languages, themes),
      h('div', { class: 'sidebar-footer' }, h('p', null, h('span', { class: 'local-dot', 'aria-hidden': 'true' }), t('app.local')), h('small', null, t('app.noTracking'))));
    const toolbar = h('div', { class: 'toolbar no-print' }, h('span', { class: 'plan-title' }, store.plan.name),
      h('div', { class: 'toolbar-actions' }, button(t('toolbar.import'), () => { void importFile(); }, 'button subtle'),
        button(t('toolbar.exportJson'), () => download('purrtion-plan.json', planToJSON(store.plan), 'application/json'), 'button subtle'),
        button(t('toolbar.exportCsv'), () => download('purrtion-portions.csv', planToCSV(store.plan, { asOf: todayLocalISO() }), 'text/csv'), 'button subtle'),
        button(t('toolbar.print'), () => { if (canLeave()) { page = { kind: 'household' }; render(); requestAnimationFrame(() => window.print()); } }, 'button')));
    const content = page.kind === 'household' ? household(ctx) : page.kind === 'cat' ? catPage(ctx, page.id) : page.kind === 'foods' ? foodsPage(ctx) : methodPage(ctx);
    const shown = flash; flash = null;
    const storeNotice = store.notice ? notice(t(`store.${store.notice}` as UiKey), store.notice === 'external-conflict' || store.notice === 'save-conflict' ? 'warning' : 'error') : null;
    const main = h('main', { id: 'main-content', tabindex: '-1', class: 'main-content' },
      notices, h('div', { id: 'import-error' }), content,
      h('footer', { class: 'page-footer' }, h('p', null, t('app.footer')), h('p', null, t('app.build', buildInfo)),
        h('p', null, h('a', { href: reportUrl, target: '_blank', rel: 'noopener noreferrer' }, t('app.report')))));
    // Re-rendering removes the focused control (Save, Delete, a language button); keep keyboard focus in the page,
    // at the top of the main region, where the notices that report the result are read first.
    const hadFocus = root.contains(document.activeElement);
    root.replaceChildren(h('div', { class: 'app-shell' }, sidebar, h('div', { class: 'workspace' }, toolbar, main)));
    // The live region is the same node on every render. It goes into the document empty and is filled a frame later: a region that
    // arrives already holding its text is generally not announced. Only the newest render fills it.
    notices.replaceChildren();
    const turn = ++renderTurn;
    requestAnimationFrame(() => {
      if (turn === renderTurn) notices.replaceChildren(...[storeNotice, shown ? notice(shown.text, shown.kind) : null].filter((n): n is HTMLElement => n !== null));
    });
    if (hadFocus) main.focus({ preventScroll: true });
  }
  // Cross-tab sync: reload when nothing is being edited; otherwise warn that saving overwrites the other tab's change.
  const editing = () => isDirty() || Boolean(document.querySelector('dialog[open]'));
  function react(result: ReturnType<PlanStore['external']>): void {
    if (result === 'reloaded') { flash = { text: t('sync.updated'), kind: 'note' }; render(); }
    // "How it works" offers the export of unreadable data, so that page is drawn again when nothing on it is being edited.
    else if (result === 'unreadable' && page.kind === 'method' && !editing()) render();
    else if (result === 'conflict' || result === 'unreadable' || result === 'cleared') {
      renderTurn += 1; // a fill still waiting for its frame would put an older notice back
      const box = root.querySelector('#app-notices');
      box?.replaceChildren(...(store.notice ? [notice(t(`store.${store.notice}` as UiKey), result === 'conflict' ? 'warning' : 'error')] : []));
    }
  }
  window.addEventListener('storage', event => react(store.storageEvent(event.key, editing())));
  // A page restored from the back/forward cache gets no storage events: compare with what storage holds now.
  window.addEventListener('pageshow', event => { if (event.persisted) react(store.checkMissed(editing())); });
  render();
}
void boot().catch(error => {
  document.querySelector('#app')!.replaceChildren(h('main', { class: 'loading' }, h('h1', null, t('boot.failed')), notice(errorText(error), 'error'),
    h('p', null, t('boot.help'))));
});
