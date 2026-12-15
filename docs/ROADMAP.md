# Roadmap

These are future items, not claims about implemented functionality. Done and therefore not
listed: weight tracking and trend suggestions, English/German localisation of the interface and
the engine messages, the energy estimator (adopting its value is the user's choice), food-label analysis and nutrient checks.

1. **Native verification and release.** Build, link and run the SwiftUI app on a Mac; exercise
   file panels, menu commands, keyboard navigation, multi-window behaviour and accessibility.
   One known question for that pass: with "English" chosen in the app's own settings, dates are
   formatted as `en_GB` whatever the system's region, so a numeric date field may show the day
   before the month to a user in the United States.
   Then application sandbox review, signing and notarisation, and a universal binary.
2. **Adjustment history.** Record each applied target change with its date and reason. The engine
   needs it for two rules that are now advice only: at most one change per 2 weeks, and a second
   plateau leads to a veterinary check (ENGINE.md §6, "Not implemented").
3. **Localised import errors and CSV headers.** Messages for a field the editors can reject are
   localised. The errors for a malformed import file (invalid JSON, wrong schema version, missing
   references, duplicate IDs) and the CSV column headers are English only.
4. **Installable offline web app (PWA).** A service worker and manifest. Nothing of this exists
   today; the site needs the network on first load.
5. **Synchronisation.** Explicit, consent-based sync between devices, with conflict handling,
   identity and deletion. No backend exists, and none is needed for the current planner.
6. **Veterinary review of SCIENCE.md.** Have a veterinarian check the open items in SCIENCE.md
   section 15 and the model decisions in section 16 before the estimator is presented as
   reviewed.
   One question was added by the audits of 2026-12-15: the suggestion "switch to maintenance"
   is computed at the ideal weight, the maintenance estimate after the switch at the current
   weight when the ideal weight is not below it (ENGINE.md §6). Which of the two should hold for
   a cat that has dropped below its ideal weight is for the reviewer to decide.
7. **More languages.** Messages and UI strings are keyed tables with one table per language, and
   number formatting follows the locale, so a further language means adding tables and tests.
8. **Round the derived ideal weight in the engine.** Adopting a weight-loss estimate stores the
   ideal weight rounded to 0.01 kg, while the estimate before it used the unrounded value; in about
   7 % of cases the next estimate is 1 kcal away from the target just adopted. Rounding the
   derived weight before use removes this. It is not a clinical change, but it moves the third
   decimal of the floor and the start in every case with a derived ideal weight, so the golden
   cases, the engine tests and the worked examples in the docs have to be recomputed together.
   Decided on 2026-12-15: after the alpha, not before it.

Also deferred: meal logging of actual intake (kept separate from the plan), native printing, and
native window-conflict detection. Food scanning or catalogue integrations and automatic target
suggestions beyond the current estimator need provenance, validation and careful failure
behaviour first. A calorie-based tool must not imply complete dietary adequacy.
