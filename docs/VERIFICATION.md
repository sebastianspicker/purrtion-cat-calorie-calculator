# Verification

What was actually run for the v2 work (engine, schema v2, estimator, UI, brand), and what was
not. These are results of executed commands, not CI results inferred from workflow files.
Each section is a dated record and is not rewritten later; the state of the GitHub workflows
and the newest test counts are in the latest dated section at the end.

## Executed

| Check | Result |
| --- | --- |
| `npm run check` | Passed: generated-file drift check, shared-file drift check, strict TypeScript type-check, build, Node tests: 359 of 359 pass |
| Swift core (`PurrtionCore`) | 56 XCTest methods passed via real `swift test`, including all 117 shared golden cases and the new floor/range regressions |
| Earlier v2 math audit | Every golden case was recomputed independently: 0 mismatches between code and specification. Defects in the model itself were found and fixed ([SCIENCE.md](SCIENCE.md) section 16) |
| Earlier v2 jsdom drive | Ran with 0 runtime errors. This is a script-level exercise, not a browser |
| Earlier v2 correctness review | The estimator was re-implemented independently and compared on 6,000 random cats: 0 mismatches. The TS and Swift engines were compared function by function. Ten UI and parity defects were found and fixed |
| Earlier v2 security review | No critical or high findings. Nine low or informational items were fixed. `apps/web/vendor/temml/temml.min.js` is byte-identical to the official npm `temml@0.13.5` file |
| Browser smoke test (`tests/browser_smoke.py`) | Passed in Chromium on a real HTTP origin, see below |

The golden cases are the same 117 for both engines (`shared/golden-cases.json`).

### SwiftPM: built, linked and tested

On 2026-10-09 the follow-up audit ran real `swift test` with permission to run outside the
filesystem sandbox. It passed all 55 XCTest methods, including the package resources and
117 golden cases, and built and linked the `Purrtion` SwiftUI executable with real macro expansion.
The initial sandbox attempt failed because the compiler cache was not writable. The earlier
53-test substitute harness is superseded by this run.

**The native GUI and staged `.app` have not been launched or visually inspected.** File panels,
menus, native persistence/recovery, window behaviour, and staged app resources remain unverified.
`./script/build_and_run.sh` was not run.

### Follow-up arithmetic and evidence audit

The audit independently recomputed the README household, CALCULATIONS.md Luna allocation,
SCIENCE.md food examples and section 13 A–E. Regression tests now pin Luna's unrounded arithmetic,
check 225 adult weight/ideal-weight/lifestyle/goal combinations in each engine, and cover reductions
above and below the floor for all three goals. Tests found no remaining mismatch in these checks.
See SCIENCE.md §16.3 for corrections and the limits of the evidence review.

### Claude review of the follow-up commit (2026-10-09)

The review recomputed, from the formulas as written in the documents and independently of
both engines, every §12.2 test vector, §13 A–E, §10.4, the §4.2 lactation table, the §2.2
comparison table, D1–D7 and the §16.3 example, the CALCULATIONS.md Luna allocation and the
README household (including Oskar's least-squares rate and Mochi's age-dependent band). All
agree at the displayed precision. The FEDIAF July 2024 PDF was read directly: the 4-step and
fresh-food equations, Table VII-9 (52–75 / 100), Table VII-10 (kitten multiples, gestation,
lactation) and Table III-4b (protein 83.3 / 62.5 adult; growth 70 / reproduction 75, with no
early/late-growth split for cats) match the engine. One engine defect was found and fixed (D8:
the default weigh-in cadence of 30 days lay outside the 28-day trend window). `npm run check`
passed after the change (358 of 358), and `swift test`, run outside the sandbox, passed 55 of 55
methods including the rewritten golden expectations.

### Continued maths/science review (2026-10-09, D9–D10)

Independent read-only reviews recomputed the formula anchors, adult comparison and lactation tables,
SCIENCE.md §13 examples, CALCULATIONS.md Luna and the README household. The displayed arithmetic agrees.
Luna's unrounded fixed energy is 159.133294 kcal, balance 8.071643619 g and delivered energy 189.726028 kcal;
Oskar's fitted rate is −0.7154213 %/week. These checks establish arithmetic, not clinical validation.

Two corrections are implemented in both engines:
- A kitten reaching its estimated adult weight stays a kitten and is referred for growth reassessment.
  Tests cover 2, 8 and 11.9 months; at/exceeded weight; all three goals; weekly monitoring; no adult
  estimate/suggestion/nutrient result; and the exact 12-month boundary. Only the two corresponding
  shared golden cases changed, with no allocation changes.
- Food warnings now use delivered whole-gram balance energy. Tests cover 0 g after rounding and
  complementary food crossing the 10 % threshold after rounding, including estimated/unknown food flags.

Primary sources checked: FEDIAF 2025 pp. 19, 50–51 and 57; AAHA 2014 weight-loss floor context;
AAHA 2021 full feline life-stage guideline and growth-diet guidance; Godfrey 2022 kitten equation;
Jewell & Jackson 2023 Table 4; German 2011 primary abstract. SCIENCE.md records the sources and remaining
uncertainty. UI evidence labels now distinguish app interpolation, interval widths and floor policy
from published equations; both apps link to the relevant guidelines and studies.

Commands/results (exit 0 unless noted):
- `npm run check`: 359/359 tests, drift checks, typecheck and build passed.
- `swift test --filter EngineTests`: 25/25 passed; `swift test`: 56/56 methods including 117 goldens
  passed, and the Mac executable built. The later added exact-birthday assertion passed in a focused rerun.
- Initial sandboxed Swift attempt exited 1 because the compiler cache was unwritable. The real tests
  above ran with sandbox escalation; this was an environment failure, not a failing assertion.
- `git diff --check`: passed.

Browser verification uses the existing Playwright test, real origin `http://127.0.0.1:5199/`, Chromium
headless shell 1248, desktop 1440 × 1080 and mobile 390 × 844. Browser plugin not available; regular
Playwright was used. The expanded test imports a loss-goal kitten at its expected adult weight and checks
that growth-diet/referral text appears, no estimated start appears and the adoption button is disabled, and the chosen
220 kcal target is unchanged. It also verifies primary FEDIAF/NRC-study links on the method page.
The first added fixture used more decimals for age than the editor permits; it was corrected to 0.67 years. The test selector for the adoption button was also corrected to assert its existing disabled state. The final expanded smoke run exited 0 with no browser errors. The kitten referral and mobile method screenshots were visually inspected; referral text, disabled adoption and source links rendered without overlap or page overflow. Screenshots are temporary at `/tmp/purrtion-science-qa/`.
Native GUI, Safari/Firefox and clinical review remain outstanding. This change is ready for Claude review,
not independently accepted by its implementer.

### Claude review of commit 458ce97 (2026-10-09, D9–D10 acceptance)

Scope: independent verification of the maths and science in `458ce97`, plus documentation
corrections. No engine, model, message or test files were changed by this review.

- **Arithmetic, independent of both engines.** A script written from the formulas as printed in
  SCIENCE.md, ENGINE.md and CALCULATIONS.md recomputed every number in SCIENCE.md §2.2, §3.1 (f(p)
  table, Vecchiato back-solve, the 4-month example), §4.1–4.2 (lactation table), §6.2, §7.1–7.2,
  §9.2, §10.4 (wet/dry/mixed food examples), §12.2 test vectors, §13 A–E, D1–D7, §16.3, the
  CALCULATIONS.md Luna walk-through and the README household (all five cats, including Oskar's
  least-squares rate and Mochi's age-dependent band on 2026-10-09). All agree at the displayed
  precision; Luna's unrounded values are 159.133294 kcal fixed, 8.071643619 g balance,
  189.726028 kcal delivered.
- **Golden cases against the specification.** A second script re-implemented the estimator,
  trend, nutrient checks, food energy and allocation from ENGINE.md (not from the engine source)
  and compared it with all 117 cases in `shared/golden-cases.json`: 5,104 fields checked, 0
  mismatches. This checks spec–implementation agreement, not clinical validity.
- **Primary source.** The FEDIAF 2025 PDF was downloaded and its text extracted. Verified
  verbatim: Table VII-9 (52–75 and 100 × BW^0.67; printed 35–45 and 60–65 kcal/kg for 4 kg),
  Table VII-10 (kitten multiples 2.0–2.5 / 1.75–2.0 / 1.5 headed only "Times MER"; gestation
  140 × BW^0.67; lactation 100 × BW^0.67 + {18, 60, 70} × BW × L with L = 0.9, 0.9, 1.2, 1.2,
  1.1, 1.0, 0.8; no body-weight definition for queens), the 4-step method (GE 5.7/9.4/4.1;
  cat digestibility 87.9 − 0.88 × CF % DM; ME = DE − 0.77 × CP, kJ 3.22), the fresh-food
  equation for cats (4 × CP + 8.5 × fat + 4 × NFE, for products "in their natural state, fresh
  or preserved, such as meat, offal, milk products, cooked starch sources"), Table III-4b
  protein (83.3 / 62.5 adult; 70 / 75 growth / reproduction) and Table VII-11 (6.25 g protein
  and 2.25 g fat per kg BW^0.67). SCIENCE.md §3.1, §4.1, §4.2, §9.2 and §15 now cite these
  checks; the "which MER" and "which body weight" questions are recorded as gaps in the source.
- **Documentation reconciled with the engine.** Three SCIENCE.md §12.6 rows described rules the
  engine does not implement (a BCS 9 stop, a 24 h / 48 h anorexia split, and a stop for
  kittens under 4 months without an adult weight). ENGINE.md is normative, so the rows now
  describe the implemented behaviour and mark the earlier wording as a draft.
- **Code review.** The TypeScript and Swift estimators, trend, nutrition, food-analysis and
  allocation modules were read against ENGINE.md §3–§7 and found consistent, including the
  D9 referral order, the D10 delivered-energy warnings and the floor/cap precedence.

Commands (exit 0 unless noted): `npm run check` 359/359 before and after the documentation
edits; `git diff --check`. `swift test` could not run inside the Bash sandbox (SwiftPM's
manifest compilation failed with `sandbox-exec: sandbox_apply: Operation not permitted`); the
owner ran it directly on 2026-10-09 at 15:42 on the reviewed tree: 56 of 56 XCTest methods
passed (CalculatorTests 18, EngineTests 25, ValidationTests 13), including the 117 shared golden
cases, and the Purrtion product built. The Swift sources were not changed by this review.

### Browser smoke test: passed in Chromium

`tests/browser_smoke.py` passed on 2026-10-09 against the final build in its default mode: a real
local HTTP origin, real `localStorage` with a reload, and the meta Content-Security-Policy
present. The follow-up run used the existing Playwright 1.57 environment with the explicitly selected
Chromium headless shell build 1248 on macOS (the environment expected absent build 1200 by default).
The test and localhost server required sandbox permission. Browser plugin not available; regular
Playwright was used. Viewports: 1440 × 1080 desktop and 390 × 844 mobile.

It covers:
- the calculation and estimator;
- the weight log, including the weigh-in date limit and same-day replacement;
- "Use estimate", plus the disabled state while the form is invalid;
- editing and decimal limits;
- import, food analysis, unit conversion (to 4 decimals) and activities;
- quick add, and the guided setup on both the ok path and the referral path (no kcal shown);
- the German interface, mobile width and dark mode;
- all method formulas rendering without a LaTeX fallback in both English and German.

The follow-up audit visually inspected the German desktop and English mobile method-page
screenshots. The earlier v2 audit also inspected light/dark screenshots and compared the SVG cat
icons against the brand sprite; those earlier checks were not repeated in the follow-up.

The run did not test downloads or OS print dialogs.

## Not verified

- Safari itself (as opposed to Playwright's WebKit build) and Edge have never been tested. The
  smoke test passed in Chromium, WebKit and Firefox on 2026-12-15 (see "Run on GitHub" in the
  round-4 section at the end).
- The CI workflow (`ci.yml`) passed in every job for the first time on 2026-12-15; all earlier
  runs failed in one job or the other. The Pages workflow last deployed on 2026-10-18.
- The SwiftUI app's windows, menus and dialogs: no test in the repository drives them. One
  dated pass with UI automation is recorded in the round-4 section at the end (2026-12-15); it
  found that the food editor did not open, and it could not see the close and quit questions. No
  check by a person is recorded. No notarised, universal or Intel binary exists.
- Opening the zipped app on a second Mac (the Gatekeeper steps in the README), and running it on
  macOS 14 or 15: every recorded run was on the owner's current system.
- The website's file download (Export JSON, Export CSV, the two backup exports): the unit tests
  cover the exported text, and no automated test clicks the buttons. ALPHA.md names Export JSON
  as the way to back up a plan, so it is worth one check by hand before the first release.
- Accessibility: no screen-reader or full audit, on either platform.
- The offline and sync features do not exist (see [ROADMAP.md](ROADMAP.md)).

## No veterinary review

No veterinarian has reviewed the estimator, its coefficients, the refer-to-veterinarian rules,
the nutrient thresholds or the example household. The tests check that the code implements the
specification and that the specification's arithmetic is right; they do not show that the
specification is clinically appropriate. The evidence, its weaknesses and the unverified points
are listed in [SCIENCE.md](SCIENCE.md) sections 15 and 16. Food values in the example
household are illustrative.

## Repository maintenance verification — 2026-11-01

The historical results above remain dated records. The latest inspected GitHub
`Check scaffold` run (39149846526, October 18) passed its web and three-browser
jobs but failed Swift 6.1 type-checking in `EngineTests.swift`. The existing local
alpha follow-up `4f2c262` adds explicit intermediate types for that expression.

Current local checks pass: Node 22 `npm ci --ignore-scripts` and `npm run check`
(360 tests); Swift 6.4.2 `swift test` (56 XCTest methods); and
`./script/build_and_run.sh --build-only` (local ad-hoc-signed macOS app, not
launched). This is local evidence, not a successful rerun on GitHub's Swift 6.1
runner. Browser smoke was not repeated for this packaging/workflow/documentation
change; the inspected remote web job passed Chromium, WebKit and Firefox.

A new synthetic archive regression (`python3 tests/test_source_archive.py`)
verifies that source ZIPs omit private agent guides/state and task/audit ledgers,
including nested/case-varied names and an outside-file symlink. Public source,
CI tests/workflows, documentation, licenses, known-issues notes and `.env.example`
remain included. The same bounded reproduction exported four private canary
files before the fix and none afterward. No real private document was used.

CI now runs automatically only for Dependabot-authored pull requests, or by
manual dispatch. Pages deployment is manual-only on `main`. Workflow lint,
parsed trigger/job guards, source-archive regression, README links and default
ignore checks pass. No push, hosted workflow run, deployment or veterinary
validation was performed. GitHub security alerts were disabled/unavailable at
the inventory snapshot, so their unavailable result is not a clean scan.

## Audit and fixes — 2026-12-15

Scope: an audit of the whole repository in ten read-only slices (TypeScript engine against
ENGINE.md, Swift/TypeScript parity, schema and validators, web state, web presentation, Mac
lifecycle, Mac views, tests, build and CI, documentation), the fixes for its findings on branch
`audit/2026-12-15` (fast-forwarded into `main` the same day), and four review passes over those fixes. Base: `ae8cf7e`.

### State of the GitHub workflows before this work

- `ci.yml` ("Check scaffold") had run 16 times and never passed as a whole. In October the web
  job passed, including the smoke test in Chromium, WebKit and Firefox (run 39149846526,
  2026-10-18), and the macOS job failed on a Swift 6.1 type-check. From 2026-11-03 the macOS job
  passed and the web job failed in the smoke test: it looked for a "Use N kcal/day as target"
  button with a number it computed itself, and commit `649c1ac` (2026-11-02) had changed how the
  button rounds. Because the three engines ran one after another in one job, nothing after that
  step ran in any engine from then on.
- `pages.yml` last deployed on 2026-10-18 from `a6f9a86`. It ran `npm run check` only.
- CI never runs on a push to `main`, so `ae8cf7e` has not been built on a GitHub runner.

### Executed on the final state of the branch

| Check | Result |
| --- | --- |
| `npm run check` | exit 0: drift checks, strict type-check, build, 450 Node tests |
| `swift test --disable-sandbox --build-system native` | exit 0: 129 XCTest methods (core and app helper tests), including the 117 golden cases |
| `CONFIGURATION=release ./script/build_and_run.sh --build-only` with `SWIFT_BUILD_FLAGS="--disable-sandbox --build-system native"` | exit 0: release app staged, ad-hoc signed, sample plan found in the bundle, `codesign --verify --deep --strict` passed; run for a fresh bundle and for replacing an existing one |
| `python3 tests/test_source_archive.py` | exit 0 |
| `python3 -m py_compile tests/browser_smoke.py` | exit 0 |

The Swift flags are needed inside the sandbox this work ran in; they select SwiftPM's older build
system. The staging script was **not** run with the toolchain's default build system (Swift
Build), which lays the resource bundle out differently. The script accepts both layouts, and a
hand-made copy of the app with the other layout passed the same `codesign` check, but the
default path as a whole is unverified.

Reproduced before fixing, with the built engine: a 28-day change of exactly 5 % missed the
rapid-change referral at some weights (6.0 → 5.7 kg computes as −4.9999999999999964); a flat
series of three weigh-ins gave a rate of 7e-31 instead of 0; the example household showed a stale
trend from 2026-10-24 on; a file marking a neutered male as pregnant gave 475 kcal/day instead
of 145; importing the same file twice replaced the kept previous plan. Each has a test in both
engines or in the web store tests.

The example household, recomputed on 2026-10-09 with the built engine, matches every figure in
the README table and in the CALCULATIONS.md walk-through. With its dates moved to another day
(`sampleAsOf`), `calculatePlan` returns the same result on 2026-12-15, 2027-02-28, 2028-02-29,
2031-06-09 and 2026-01-01 (tested in both engines).

### Not run

- **`tests/browser_smoke.py`.** No browser starts in the sandbox. The test was changed (three
  stale steps, two assertions that could not fail, new steps for the reference-only estimate,
  the veterinarian's target and the wizard's referral) and then read step by step against the
  web code by a reviewer: about 175 actions and assertions traced, none expected to fail. Not
  decidable by reading: the layout-overflow checks, the MathML counts and the final "no console
  errors" assertion. It has to be run in Chromium, WebKit and Firefox before the next deploy;
  the Pages workflow now does that for Chromium and WebKit.
- **The Mac app itself.** The changed views (Add food, the tab lock, the wizard's steps, the
  quit prompt with an open wizard, "Next weigh-in", colours) are covered by unit tests of their
  helper logic only. The checklist for the hand check is in the handoff note of this work.
- **The workflows on GitHub.** Both files parse and were read by a reviewer; neither has run
  with these changes.

### Audit items left open

- Mac, needs the running app: whether the window-close guard survives SwiftUI replacing the
  window delegate; whether a number field scrolled out of view drops its error; File → Import
  under an open sheet; the import flag after a cancelled quit.
- Screen readers: whether success notices on the website are announced.
- A plan at the very limits of the validator (about 10 MiB) exports from the Mac slightly above
  the import limit of both apps.

## Audit round 2 — 2026-12-15

Scope: a second read of the whole repository in ten read-only slices cut differently from the
first round (TypeScript engine against ENGINE.md, Swift/TypeScript parity, web state and
security, web pages, Mac lifecycle, Mac views, web/Mac text and rule parity, build and CI, a second
trace of the browser smoke test, documents against code), the fixes for its findings on branch
`audit/2026-12-15-round2`, and two review passes over those fixes. Base: `1bd4f54`.

### What it found

No defect that loses data without a prompt, and no difference between the two engines. Three
findings would have hurt the alpha:

- **The browser smoke test could not pass.** Its cross-tab step opened a second page in the
  private context that `browser.new_page()` creates, which Playwright refuses. The step was added
  on 2026-12-11 and had never run, because the test stopped earlier (see the section above). The
  test now creates its context explicitly. Since the Pages deploy runs this test first, the
  deploy would have failed.
- **A regression from round 1.** Round 1 made both validators reject C1 control characters and
  the line and paragraph separators. A plan saved before that with such a character in a note
  (a pasted line separator is enough) would have opened in recovery mode, with the example
  household shown in place of the user's plan. Both apps now repair these characters when a plan
  is read (ENGINE.md §9); the validators stay strict for editor input.
- **The guided setup did not store the estimated ideal weight** when the user chose the
  weight-loss estimate as the starting target (ENGINE.md D3), in either app. The ideal weight was
  then re-derived from each new weight, and "ideal weight reached" could never be suggested.

Also fixed: limits on the weekly rate compared exactly in floating point (the same −2 %/week was
a referral from 3.06 kg and not from 5.1 kg); a save refused after a missed cross-tab change was
dropped by the next change in the other tab; the wizard called a body condition score of 1 to 3
"ideal"; a hidden muscle-condition answer could refer a young cat in the Mac wizard; invalid text
in the Mac wizard's manual target removed the field it was typed in; File → Import and Export
could be invoked beneath an open sheet; the window-close guard could lose the window's own
delegate; body-condition texts, the name of the floor and the default-lifestyle description
differed between the apps; form fields had borders below 3:1 contrast; several statements in the
README, ALPHA.md and SCIENCE.md that did not match the engine.

### Executed on the final state of the branch

| Command | Result |
| --- | --- |
| `npm run check` | exit 0; 458 Node tests pass |
| `swift test --disable-sandbox --build-system native` | exit 0; 139 tests, 0 failures |
| `SWIFT_BUILD_FLAGS="--disable-sandbox --build-system native" CONFIGURATION=release ./script/build_and_run.sh --build-only` | exit 0; the staged app passes `codesign --verify --deep --strict` |
| `python3 tests/test_source_archive.py` | OK, 2 tests |
| `python3 -m py_compile tests/browser_smoke.py` | exit 0 |
| `git diff --check` | exit 0 |

### Run by the owner after the merge (2026-12-15, commit `34449bd`, macOS, outside the sandbox)

| Command | Result |
| --- | --- |
| `CONFIGURATION=release ./script/build_and_run.sh --build-only` (the toolchain's default build system) | exit 0, "Built …/dist/Purrtion.app": the sample plan is in the bundle and `codesign --verify --deep --strict` passes with that bundle layout too. One compiler warning (a deprecated `String(cString:)`, removed since) |
| `python tests/browser_smoke.py` (Playwright 1.65.3, Chrome for Testing 159) | PASS |
| `python tests/browser_smoke.py --engine webkit` (WebKit 27.2) | PASS |
| `python tests/browser_smoke.py --engine firefox` (Firefox 159.0) | not run: the browser exited at launch ("Could not find profile folder"), before the site was loaded |

This is the first complete run of the smoke test since 2026-11-02 and the first one that reached
its cross-tab step. The Firefox failure is in starting Playwright's Firefox build on this Mac,
not in a step of the test.

### Not run

- **`tests/browser_smoke.py` in Firefox** (see above), and in WebKit on Linux, which is what the
  Pages workflow uses: whether that build supports `input type="date"` (one assertion on
  `validity.rangeOverflow`) is still open.
- **The Mac app itself.** The changes to the close guard, the File menu under a sheet, the
  wizard and the button colour are covered by unit tests of their helper logic only.
- **The workflows on GitHub**, and with them a build with the Swift 6.1 toolchain of the
  `macos-15` runner: everything here was compiled with Swift 6.4.

### Left open

- Whether a number field in the Mac editors loses its error when it is scrolled far out of view.
  The grouped form is believed not to create its rows lazily, in which case nothing happens; if
  it does, the last valid value is kept and shown again, and Save is enabled. It needs one
  observation in the running app.
- A weigh-in that is removed leaves the body condition score it wrote in the profile (as
  ENGINE.md §1 specifies); a first birthday in a 365-day year falls one day late (ENGINE.md §2
  counts days). Both are specification choices, not defects.
- The energy shares of a food are rounded one by one and can add up to 99 or 101 %. Decimal
  places of grams and kcal differ between the two apps in three places. Keyboard focus falls to
  the page after a row is removed on the website.
- A plan at the validator's size limit exports slightly above the 10 MiB import limit; a
  symlinked `plan.json` on the Mac gets no copy of an external change; whether Foundation and
  JavaScript resolve duplicate JSON keys the same way.
- Import-file errors and CSV headers are English only (ROADMAP.md).

## Audit round 3 — 2026-12-15

Scope: a third read of the whole repository in ten read-only slices, cut differently again (the
round-2 changes re-read for regressions, in two slices; the TypeScript engine run with about
700,000 generated inputs against the rules of ENGINE.md; three features traced through both apps
from input to stored file: profile, estimate and weight log; foods and portions; everything that
reads or writes a plan; accessibility of both apps, with every colour pair computed; all texts
proofread in English and German; the tests themselves, by mutating the engine; release material
as an outsider reads it), the fixes for its findings on branch `audit/2026-12-15-round3`, and two
review passes over those fixes. Base: `f5a4843`.

### What it found

No difference between the engines and no rule of ENGINE.md broken: the generated runs (estimates,
trend, allocation, nutrition, validation round trips, dates) matched the audit slice's own
implementation of each rule in every case, including every limit tested exactly at, just below
and just above. The defects were in the layers around the engine:

- **The Mac food editor stored analysis values nobody had entered.** Switching the analysis on
  filled every field with 0, which is a valid value, so Save was enabled. A wet food saved that
  way at 0 % moisture was counted at about four times its energy, with no warning. The fields now
  start empty and block Save until they are filled, as on the website.
- **The website added the balance grams of different foods into one "total"** (518 g of kibble,
  wet food and raw mix for the example household), against CALCULATIONS.md. The total is now
  shown only when every cat has the same balance food.
- **Four texts said something the code does not do.** The rapid-weight-change referral did not
  say that its weekly limits apply to loss only; "weight loss is not indicated" blamed the body
  condition score when the stored ideal weight was the cause; the weigh-in help claimed that any
  weigh-in with a score updates the body condition score (only the newest does); the caption of a
  stored ideal-weight estimate claimed a weight-loss plan. In German, two sentences of the Mac's
  "How it works" page could be read as statements about the user ("Sie ändert Ihren Zielwert nie
  von selbst").
- **Website storage.** A change kept in memory because storage held unreadable data, or because
  its write failed, was replaced by the next save of another tab; a refused save stayed "unsaved"
  for ever when the other tab then stored the same plan; a storage event queued behind an import
  or reset dialog put the other tab's older plan back on screen without storing it. The store now
  protects every change that did not reach storage until it is saved or explicitly discarded, and
  acts on what storage holds, not on the value an event carries.
- **Mac backups.** A backup copy kept the date of the file it copied, so the copy of a restored,
  old-dated `plan.json` was the first to be pruned; and importing the same file repeatedly pushed
  the backup of the user's own plan out of the five that are kept.
- **Tests.** Ten safety rules could be broken without any test or golden case failing (for
  example: a chronic condition on a kitten, three of the four acute conditions, the neonate
  limit, the floor on the weight-loss start, the floor on a suggested increase). Each now has a
  test at its exact limit in both suites.

Also fixed: the Mac editor saved a typed ideal weight without its source; a pasted weigh-in that
never parsed did not block Save on the Mac (it now does, and the view cannot be switched while a
number is marked); a goal-only suggestion claimed to change the target
source; an emptied ideal weight kept its hidden "estimate" source on the website; the website
kept a declared energy value beside an analysis source, where a stale value could block Save;
the Mac's "How it works" page lacked the fresh-food equation; three Mac sheets ignored Return and
Escape; the sticky Save bar could cover the focused field; the selected body condition score was
invisible in forced-colours mode; the referral chip on the Mac was below 4.5:1; the status of a
cat was missing from the Mac household card's VoiceOver label; the two apps coloured
"reference only" and "more information needed" the opposite way round; a sparse array passed the
TypeScript validator; the source archive shipped untracked files from a work tree whose
repository lies elsewhere; ALPHA.md did not say where to get the Mac app.

Audit claims checked and rejected: that `actions/setup-node@v7` might not exist (the tag exists),
and that private vulnerability reporting might be off (it is enabled, as are issues).

### Executed on the final state of the branch

| Command | Result |
| --- | --- |
| `npm run check` | exit 0; 471 Node tests pass |
| `swift test --disable-sandbox --build-system native` | exit 0; 147 tests, 0 failures |
| `SWIFT_BUILD_FLAGS="--disable-sandbox --build-system native" CONFIGURATION=release ./script/build_and_run.sh --build-only` | exit 0; the staged app passes `codesign --verify --deep --strict` |
| `python3 tests/test_source_archive.py` | OK, 3 tests |
| `python3 -m py_compile tests/browser_smoke.py` | exit 0 |
| `git diff --check` | exit 0 |

The Swift commands ran with `CLANG_MODULE_CACHE_PATH` and `SWIFTPM_MODULECACHE_OVERRIDE` pointing
into the sandbox's temporary folder, because the system's module cache was not writable there.
The three new Swift tests of the file store and the encoder were also run against the code
without their fixes, where all three fail.

### Run by the owner after the merge (2026-12-15, commit `5587604`, macOS, outside the sandbox)

| Command | Result |
| --- | --- |
| `npm run build` | "Website built in dist/web" |
| `python tests/browser_smoke.py` (Chromium, the Playwright 1.65.3 install of round 2) | PASS |
| `python tests/browser_smoke.py --engine webkit` | PASS |

Both runs went through every step, including the changed one (one amount per balance food and no
household total for the bundled sample) and the cross-tab step, whose notices are now filled one
frame after a render.

### Not run

- **`tests/browser_smoke.py` in Firefox**, and in WebKit on Linux: as in round 2. The website
  changes of this round that the test does not assert (page titles, the food form's computed
  energy in the food's unit, forced colours, the room below a focused field) have not been
  looked at in a browser.
- **The Mac app itself.** The food editor's empty analysis fields, the Return and Escape keys in
  three sheets and the weigh-in field's error state are not covered by unit tests.
- **The workflows on GitHub**, a build with Swift 6.1, and Firefox: as in round 2.

### Left open

- **Adopting a weight-loss estimate can move the estimate by 1 kcal.** The estimate is computed
  from the ideal weight derived from the body condition score; adopting it stores that weight
  rounded to 0.01 kg (ENGINE.md D3), and the next estimate is computed from the rounded weight.
  In about 7 % of cases the start then differs by 1 kcal from the target just adopted (4.0 kg,
  score 6: target 142, start 143), and the button offers 143. Computing the target from the
  rounded weight in the apps would only move the 1 kcal to before the click; the clean fix is in
  the engine (round the derived ideal weight before use), which changes golden cases and is the
  owner's decision.
- On the Mac, "I know the neuter date" starts with today's date, and switching the age mode
  clears a birth date in the draft; the website keeps both until Save. The Mac shows the weight
  chart from one weigh-in and draws the derived ideal weight, the website needs two weigh-ins and
  draws only a stored one; the Mac gives the next weigh-in as a date, the website in days; a
  referred cat's portions panel lists warnings on the website and activity portions on the Mac.
- The printed start figure is capped at 3000 kcal while the range beside it is not (a nursing
  queen above about 22 kg). `roundToEditorPrecision` leaves the activity shares unrounded when
  rounding the analysis percentages of the same plan would make it invalid.
- Website: a field's help text is inside its label and is read twice by a screen reader; wide
  formulas cannot be scrolled by keyboard in Safari; the chart and ruler repeat their caption as
  an accessible name. Mac: in dark mode the card shadow is light and the outline is at full
  strength, and the reference band of the ruler is grey, not sky as DESIGN.md says.
- The two apps still name several things differently in German (food list, "How it works",
  activity, lifestyle levels, quick add, weigh-in on the Mac); the loading and no-JavaScript texts
  of the website are English only.
- Still untested: the life-stage labels at 1 and 7 years, the first day after neutering, lactation
  week 3, and the delete guard of `build_and_run.sh`. The golden cases have no generator in
  the repository: a change to their expected values can only be checked against the engines.

## Audit round 4 — 2026-12-15

Scope: a fourth read of the whole repository in ten read-only slices, cut differently again (the
round-3 changes re-read for regressions, in two slices; ENGINE.md traced sentence by sentence
into both engines; the website's and the Mac app's flows that round 3 did not trace: guided
setup, quick add, activities, import and export, menus and quit; a security review of the whole
repository; dates, time zones, number input and output; whole plans at the validator's limits
and what happens to references when something is deleted; the visual layer against DESIGN.md,
with contrast computed; a dry read of the GitHub workflows and of every instruction in the
docs), the fixes for its findings on branch `audit/2026-12-15-round4`, and two review passes
over those fixes. Base: `512c36e`.

### What it found

No difference between the engines, no number in ENGINE.md that differs from
`shared/energy-model.json`, and no vulnerability: no plan text reaches markup, a URL or a style;
a crafted import cannot pollute prototypes; the scripts' delete and path guards hold; the
workflows give a fork no token. About 85 hand-built plans at the limits and 20,000 random ones
went through validation and calculation without an error, a NaN or a negative amount, and the
date functions gave the same results under six time zones. The defects, about 50, none of them
serious, were again in the layers around the engine:

- **Website backups on import and reset.** The copy kept before an import or reset was this
  tab's view of storage, not what storage held: if another tab had saved in between, its plan was
  replaced without a copy, or unreadable text went under the key for the previous plan, where the
  next import erased it. And when the import's own write failed (the import limit is above a
  browser's usual quota), the earlier backup had already been overwritten with a copy of the
  plan that was still stored. The copy is now taken from storage at that moment, filed by
  whether it can be read, and put back if the write fails.
- **The guided setup on the website could lock up.** A date field holds a year such as 0020
  while the year is being typed. The age step stored it and then failed with the engine's English
  error; after that every Next and Back failed before doing anything, and only Cancel worked. The
  same English text appeared in the cat form for the birth date, the neuter date and the weigh-in
  date. All four are now checked first and refused in the user's language.
- **The CSV export could show a start below the floor.** "Estimate start" was rounded to the
  nearest whole kcal, 1 kcal less than both apps show when the start sits on a fractional floor
  (3.5 kg, weight loss: file 100, screen 101, floor 100.06). Both engines now write the figure
  the apps print. The floor in the ruler's legend is rounded up for the same reason, in both
  apps: the whole number shown there must itself pass as a target.
- **A weigh-in could be dated yesterday.** The date field showed the day the page or window was
  opened and was never brought up to date; an entry added after midnight was stored on the old
  day without a prompt. On both apps the field now follows today until the user sets a date.
- **The Mac household card added the fixed-meal grams of different foods into one figure**
  (350 g of three wet foods in the example), the mix-up round 3 removed for the balance food.
  The row is gone.
- **Mac: unparsed text could still be dropped without a question.** Round 3 stopped the switch
  between Plan and Weight log while a number field held text that is not a number, but the
  sidebar and Quit still did not ask. They now do, in the cat editor and in the Foods and
  Activities sheets.
- **Source archive.** A copy of the source inside another repository, with no repository of its
  own, was packaged with every file in it; and the script refused to run when the repository's
  path was spelled with different capitals than on disk. It now asks git where the folder lies
  in its work tree, and refuses a folder that is not at the top.
- **Dark mode.** The cat icons in the picker are drawn in fixed colours with a dark outline and
  disappeared on the dark tile (contrast 1.05:1), in both apps. They now sit on a white disc, as
  on the avatar.
- **Specification.** ENGINE.md contradicted itself about the weight used by the suggestion
  "switch to maintenance" (see "Left open"); it named a key that does not exist
  (`defaults.assumedDryMoisture`), did not say that a new weigh-in also sets the body condition
  score, and described a label the apps do not use.

Also fixed. Website: recovery mode stayed on, and every save stayed refused, after the unreadable
data had been removed from storage; "export it under How it works" could not be followed on that page until it was
left and reopened; the guided setup kept the plan it opened with after another tab deleted a
food it had chosen, and failed with an English validator text; a pasted number with a space
around it was refused by the browser although the app accepts it; changing a food's energy unit
and back changed a typed whole number by 0.0001 (351 kJ/100 g became 350.9999); leftover text in
the energy field blocked Save although the energy came from the analysis; the weight chart's
axis could go below 0 kg and its date labels could overlap or read the same across a year; the
labels of chart and ruler shrank to under 8 px on a phone; a printed household plan cut off the
activities table after a few cats, and a printed cat page showed an empty box; the disabled
"Add a cat" button at the cat limit looked enabled; the nutrient check said an analysis was
missing when the foods supplied no energy; the no-JavaScript text is now in both languages.
Mac: the guided setup gave no reason when a typed target was out of range, accepted a name that
is too long until the summary, never went back to the estimate after a forced "own target",
numbered a meal with a number already in use, and rounded an out-of-range weight so that it
read as in range; quick add offered "provisional estimate" as the source of a typed target; the
food editor could put back a computed energy value that was no longer current, converted the
last valid number when the unit changed under unparsable text, and turned an entered moisture of
0 % into "not entered" on a switch to dry food; the floor label of the ruler ran through its
line in German; the quit prompt in recovery mode did not mention an unfinished sheet. Both
apps: the overweight note claimed the estimate always uses the estimated ideal weight.
Workflows: one step of the browser test depended on how an engine validates date fields and
would probably have failed in WebKit on Linux, which gates the Pages deploy; it now checks the
attribute. Docs: the release steps did not say to tag before building; SECURITY.md did not
list the second name of the v1 backup; DESIGN.md did not say where the two apps differ.

### Executed on the final state of the branch

| Command | Result |
| --- | --- |
| `npm run check` | exit 0; 479 Node tests pass |
| `swift test --disable-sandbox --build-system native` | exit 0; 149 tests, 0 failures |
| `SWIFT_BUILD_FLAGS="--disable-sandbox --build-system native" CONFIGURATION=release ./script/build_and_run.sh --build-only` | exit 0; the staged app passes `codesign --verify --deep --strict` |
| `python3 tests/test_source_archive.py` | OK, 4 tests |
| `python3 -m py_compile tests/browser_smoke.py` | exit 0 |
| `git diff --check` | exit 0 |

The Swift commands ran with `CLANG_MODULE_CACHE_PATH` and `SWIFTPM_MODULECACHE_OVERRIDE` pointing
into the sandbox's temporary folder, as in round 3. Each new test was read against the code
before its fix by a reviewer; none of them would pass there.

The Node suite ran on Node 26 and the Python tests on Python 3.15, the versions on the owner's
Mac; the workflows use Node 22 and Python 3.12. The code was searched for syntax newer than
those and none was found, but the first workflow run will be the first run on them.

**Added after the merge (commit `5b31918`):** `npm run check` was run again with Node 22.24.0
on the PATH (the `node` package from the npm registry, installed into a temporary folder): exit
0, 479 tests pass. `tests/test_source_archive.py` and the byte-compilation of the two Python
scripts were run with Python 3.11.18 and 3.13.18: OK, 4 tests each. Python 3.12 itself is not
installed here.

### Run by the owner after the merge (2026-12-15, commit `2a12585`, macOS, outside the sandbox)

| Command | Result |
| --- | --- |
| `npm run build` | "Website built in dist/web" |
| `python tests/browser_smoke.py` (Chromium) | PASS |
| `python tests/browser_smoke.py --engine webkit` | PASS |
| `CONFIGURATION=release ./script/build_and_run.sh --build-only` (on `e5bac2a`, which adds only this record; default build system) | "Build complete!", `Info.plist: OK`, app staged with build id `e5bac2a` |

Both browser runs went through every step, including the two changed ones: the birth-date limit asserted
as an attribute, and the guided setup given the birth date 0020-05-01, which it refused with the
translated message and then carried on from. The steps that touch other changed code (the energy
field switched off while a food's source is the analysis, the weigh-in date that follows today
until it is set) passed as well.

### Run on GitHub (2026-12-15, workflow "Check scaffold", run 49638414288, commit `12ea14b`)

Started by hand on the branch `audit/2026-12-15`, which held the state of local `main`. All five
jobs passed. It is the first run of this workflow in which every job passed.

| Job | Runner | Result |
| --- | --- | --- |
| `web` | Ubuntu, Node 22.23.5, Python 3.12 | `npm run check` and the source-archive tests pass |
| `browser (chromium)` | Ubuntu | smoke test PASS |
| `browser (webkit)` | Ubuntu | smoke test PASS |
| `browser (firefox)` | Ubuntu | smoke test PASS |
| `macos` | macOS 15, Swift 6.1.2 | shared files in step, `swift test` 149 tests with 0 failures, release build staged and verified |

This is the first run of the current code in Firefox, in WebKit on Linux, on Python 3.12 and
with the Swift 6.1 compiler.

A second run on the same branch, after the Mac fix described below (run 49651357868, commit
`7fd8823`), passed in all five jobs as well.

### The Mac app, driven with UI automation (2026-12-15)

The staged release app was started and operated through macOS accessibility and screenshots (a
desktop-control tool, by Claude with the owner's approval), on the owner's Mac with macOS 27.2,
in three passes. Nothing was saved: every sheet was cancelled, and `plan.json` had the same
checksum before and after. It is the first recorded look at the running Mac app.

**Defect found and fixed.** In the builds of `e5bac2a` and `110e968`, "Add food" and "Edit" in
the Food library did nothing: the food editor never opened. "Reset to sample plan" did not show
its confirmation either. The state behind these presentations was read only by the `.sheet` or
`.confirmationDialog` modifier and not by the view's `body`; a build in which `body` reads the
state opens them (for the food editor: four builds with the read and two without, same clicks;
for the reset: one build each). The sheets of the
window's root view (guided setup, quick add, activities) and the dialogs inside a sheet were
not affected. Why SwiftUI needs the read here is not known. The fix is one helper,
`presentationTrigger`, applied to every sheet and dialog of the detail pages: food editor,
reset, remove cat, discard edits, use the estimate, apply a suggestion, replace a weigh-in, and
delete food. No unit test can catch this; a new sheet or dialog has to be opened once in the
running app.

Seen working on the fixed build: "Add food" (repeatedly) and "Edit" open the editor; the
confirmations of "Reset to sample plan" and "Remove cat" come up and Escape cancels them. The
other four dialogs carry the same fix and were not opened.

| Area | Result |
| --- | --- |
| Food editor: 351 kJ/100g to kcal and back shows 351, also by way of the analysis source | pass |
| Food editor: text that is no number shows its error and disables the unit menu until corrected | pass |
| Food editor: an analysis starts empty ("Not set"), lists what is open, Create disabled; wet food without moisture shows the hint and no figure; with moisture 80 the computed energy appears (89,4 kcal/100 g for 10/5/1/2) | pass |
| Food editor: label source takes the current computed value (121,8 after fat 10, not 89,4) on a food without an earlier label value; a typed label value is restored instead, as designed | pass |
| Food editor: moisture 0 survives dry → wet → dry; Escape closes the sheet without a question | pass |
| Existing food with an analysis: cleared fat disables Save with the message, typing it again or typing 0 enables Save | pass |
| Cat editor: unparsed weight text, then a click on another cat or ⌘Q: the app asks Save / Discard / Cancel; Discard restores the value | pass |
| Cat editor: `3S` in a meal's grams and `3,5 kg` in the weight log show the error, block Save and the tab switch | pass |
| Daily plan: one amount per balance food under "Prepare today", no total of the fixed meals | pass |
| Weight log: the date shows today; an empty log says "Weigh today to start the log" | pass |
| Guided setup: sex on the name step, age 35 refused, a name over 120 characters refused, the goal sentences for BCS 2 and 5, `250x` as own target blocks Create, 3500 shows the range note, meals are numbered with the first free number | pass |
| Quick add: the source menu offers owner and veterinarian only | pass |
| Estimate panel: the big number equals the number in "Use … kcal/day as target"; the legend's floor is a whole number; "floor" and "Untergrenze" stand to the right of the dashed line | pass |
| Icon picker: icons on white backing (light mode) | pass |
| How it works: the line "ME fresh = 4P + 8.5F + 4 NFE" | pass |
| Escape closes the Activities, Quick add and food sheets | pass |

Not confirmed, because the tool cannot see or reach the element, which says nothing about the
app: the question on ⌘W and on the red close button; the question on ⌘Q while a sheet is open
(no question was seen and the app stayed open); "Why this number", which did not open.

Not run: anything that saves, imports, exports or opens a file panel; Return as the default
button of a sheet; the re-selection of "Use … kcal/day" after a medical flag is removed in the
guided setup; ⌘O and ⇧⌘S while a sheet is open; recovery mode; a second
copy of the app; dark mode; VoiceOver; German menus (one German screen was looked at for the
ruler label, and the Settings window's title was English there).

### Not run

- **The Mac app by a person.** The automated look above covers what it lists and no more; the
  checklist in the handoff note names the rest.
- **The Pages workflow** on the new state. It is started once this branch is on `main`; its
  result is not recorded here.
- **Print previews, a phone, dark mode on screen.** The changes to the printed plan, the dialog
  height on a phone and the icon picker in dark mode follow from reading the stylesheet.

### Left open

Decided on 2026-12-15 where each of these goes (ROADMAP.md): the first to the veterinary review
(item 6), the second to the first check of the running Mac app (item 1), and the rounding of the
derived ideal weight to after the alpha (item 8).

- **"Switch to maintenance" and the estimate after the switch use different weights.** When a
  cat on a weight-loss plan is at or below its ideal weight, the suggestion is computed at the
  ideal weight; once the goal is maintenance, the estimate uses the current weight when the
  ideal weight is not below it. For a cat that has dropped below a stored ideal weight the two
  differ (4.0 kg, ideal 4.4 kg: suggestion 202 kcal, estimate 190 kcal), and the app then offers
  190 as the new start. ENGINE.md now states this where it used to contradict itself. Which
  weight should hold is a clinical choice and waits for the veterinary review; the code is
  unchanged.
- The Mac app formats dates as `en_GB` whenever English is chosen in its own settings, whatever
  the system's region; a date field could then show day before month to a user in the United
  States. It needs a look at the running app, and several tests assume the fixed locale.
- In recovery mode on the website, an import made after another tab stored a readable plan keeps
  that plan as the previous one and no longer keeps this tab's copy of the unreadable text; the
  other tab has filed it already unless it runs an older build.
- The earlier items still stand: the 1-kcal shift after adopting a weight-loss estimate, the
  differences between the two apps listed in round 3, formulas that cannot be scrolled by
  keyboard in Safari, the German terms that differ, and the untested limits named there.
