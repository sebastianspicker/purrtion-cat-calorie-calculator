# Alpha testing

Purrtion is in alpha: it works end to end, but it has had few users, the medical content has not
been reviewed by a veterinarian, and details may still change. Please test it with the example
household or with a copy of your own data, keep an exported backup, and report what goes wrong.

On the website, prefer the example household or made-up names. The site is a GitHub Pages
project site, and browsers give every site of the same GitHub account one shared storage area,
so another site of that account could read the saved plan ([SECURITY.md](../SECURITY.md)). The
Mac app keeps its plan in a file on your Mac.

Nothing in Purrtion is veterinary advice. See the disclaimer in the [README](../README.md).

## What you can test

- **Website:** <https://sebastianspicker.github.io/purrtion-cat-calorie-calculator/>. Use a
  current version of Chrome, Edge, Safari or Firefox. An automated test runs in Chromium (the
  engine of Chrome and Edge) and WebKit (Safari's engine) before each deploy; Firefox is tested
  less often, and older browsers not at all. The footer shows the version and build you are
  running.
- **Mac app:** macOS 14 or later on a Mac with Apple silicon. This alpha has no build for Intel
  Macs. Download the zip from the newest pre-release on the repository's
  [Releases page](https://github.com/sebastianspicker/purrtion-cat-calorie-calculator/releases);
  the release notes give its SHA-256 checksum (`shasum -a 256 <file>` prints it for your
  download). The app is not notarised, so macOS asks you to allow it once; the steps are in the
  README under [Share the app with testers](../README.md#share-the-app-with-testers). Settings
  (⌘,) shows the version and build.

Both start with an example household of five cats. Its dates are set relative to the day you
open it, so the kitten is four months old and the last weigh-in is from today. Change anything
you like; "Reset to the sample plan" on the "How it works" page brings it back.

## Known limitations

- **No veterinary review.** The equations and thresholds follow published guidelines
  ([SCIENCE.md](SCIENCE.md)), but no veterinarian has checked the result.
- **The Mac app's interface has no automated test.** The engine, storage and helper logic have
  automated tests. The windows, menus and dialogs do not, and they have not been checked
  systematically yet ([VERIFICATION.md](VERIFICATION.md)); expect rough edges there.
- **No sync.** The website and the Mac app each keep their own plan. Move a plan with JSON
  export and import.
- **Browser data stays in that browser.** A different browser, a private window or cleared site
  data starts with the example household again.
- **After a website update, reload once.** Browsers may keep parts of the old version for up to
  ten minutes. If the page stays on "Opening your feeding plan…", reload it.
- **English only:** the error messages for a broken import file and the column headers of the
  CSV export. Everything else is available in English and German.
- **Printing** works on the website only.
- **Advice, not rules:** "change the target at most once in two weeks" and "see a veterinarian
  after a second plateau" are shown as advice; the app does not track them.
- **Not there yet:** offline installation, meal logging, more languages
  ([ROADMAP.md](ROADMAP.md)).

## Back up and restore your plan

Website:

1. Choose **Export JSON** in the toolbar. The browser saves a `.json` file with the whole plan.
2. To restore it, or to load it in another browser, choose **Import**, pick the file and
   confirm. The import replaces the current plan.
3. The plan that an import or a reset replaced is kept once. "How it works" → **Export the plan
   before the last import or reset** gives it back as a file.

Mac app:

1. **File → Export plan as JSON…** saves the plan; **File → Import plan…** loads one and replaces
   the current plan.
2. Each import or reset first copies the current file to `plan-backup-….json` in
   `~/Library/Application Support/Purrtion/` (the five newest are kept; importing the plan that
   is already loaded makes no new copy). To go back, import one of those files. The Library
   folder is hidden in the file panel: press ⇧⌘G there and paste the path, which Settings (⌘,)
   also shows.
3. If the app says the saved data could not be read, it shows the example household and leaves
   your file alone. An export then holds the example, not your data. Your file is `plan.json` in
   the same folder; a reset or an import first copies it to `plan-recovery-….json`, which is
   never deleted by the app.

To move a plan between the website and the Mac app, export it on one side and import it on the
other.

An exported file contains your cats' names, weights, ages, health notes and weigh-ins. Keep it
somewhere private.

## Report a problem

Use **Report a problem** in the website's footer or **Help → Report a Problem…** in the Mac app.
Both open the issue tracker:
<https://github.com/sebastianspicker/purrtion-cat-calorie-calculator/issues>.

Please include:

- website or Mac app, and the version and build shown there;
- your browser and its version, or your macOS version;
- what you did, what you expected and what happened instead; a screenshot helps.

The issue tracker is public. Do not attach your exported plan unless you are happy to publish
what it contains; if a problem only shows with your data, say so and describe the cat (age,
weight, goal) instead. For anything that should not be public, see [SECURITY.md](../SECURITY.md).
