# Handoff (2026-12-24)

**Status:** Cards, banners, headlines in shapes, and the old app's borders and lines work in the app and in tests. A quarter-fold card with a border printed and folded successfully (2026-12-24); banners and calendars not tried on paper yet.

## Now
- Nothing running. The folder is still `Printshop` (as in mac-build-kit's `projects.txt`); only the app is called Fanfold.

## Done lately
- App icon: `Resources/Fanfold.icon`, drawn by `research/make_icon.py`, compiled by `build-config.sh`. Built and tested in a separate copy;
  `build/Fanfold.app` gets it at the next `./build.sh` (the user was using that app).
- 33315fb M7a: borders and lines (`Border.swift`, `PrintShopBorder.swift`) in the art library, on the page and in imports; document format version 5.
- 56d560a M5: banners across or down, tiled with overlap and cut marks (`Banner.swift`); the old bulletin-board banner imports on its three sheets again.
- 353ecc4 M4: greeting cards (`Imposition.swift`: panels, folds, sheets), headlines in 16 shapes (`Headline.swift`), View > Printed Sheets,
  document format version 4. October 2008's headline matches its PDF.
- 85de9aa M3: art library; its art is a copy in `~/Library/Application Support/Fanfold/Art` (712 MB with borders, not in git or the DMG).
- cfa09f0 M2: `.psf` import (File > Import, the start sheet, `fanfold-tool import`), text with mixed looks, six-week grids, writing in neighboring
  days, line and outline thickness; document format version 3.

## Next
1. Fix what the user finds on paper.
2. M7b: the 5,051 ready-made designs. Most open already; see PRD section 5 for what they lack. Start with the page's background and `PANL`, and
   measure with `fanfold-tool check-designs FOLDER OUT [WORD]` (its worst 60 as pictures; build it with `-c release`).
3. M6: dot matrix and retro mode.

## Open leads
- Dragging from the art panel to the page is only tested in parts (what is dragged, and what the page does with it), not with a real mouse.
- Of 246 borders, three kinds have no example to compare with: middle pieces, pieces that aren't turned over, and the one-piece ones.
- Checks: `swift test` (Swift Testing for the library, XCTest for the canvas: Swift Testing's runner can quit with success partway when AppKit
  events stop the main run loop, so `run_tests` checks that both finished). `research/drive_app.sh OUT` works the real app from inside for
  about a minute (all passed 2026-12-23); the Mac must be unlocked and the app in front, or its command-key checks fail. `DRIVE_ONLY=card` is shorter. `research/import_all.sh OUT` imports and draws all 45.
  `research/compare_pdf.swift` compares words with the old PDFs: October 2008 has them all, about 4 points from their old places.
- macOS's font service, asked by several threads at once, sometimes never answers, or says an installed font is missing. All lookups go through
  `TextLayout.withFonts` or `hasFamily`, never `NSFont` directly. `research/repeat_tests.sh` counts failures and hangs under load.
- Two test runs at once could get the same "unique" pasteboard (macOS names them by the clock), which failed canvas tests now and then;
  the tests name their own since 2026-12-23.
- `research/test.sh` runs both test sets at once; `research/mutate.py` breaks the sources one way at a time to see whether tests notice.
- Old-file scripts in `research/`: `psf.py` (tree, survey), `psf_story.py`, `psf_fonts.py`, `psf_objects.py`, `psf_calb.py`, `psf_heads.py`.
  `border_uses.py` finds designs with borders. Not handled: several looks inside one paragraph of a text box (no sample has it), drawn shapes.
- NewZurica, the old calendars' font, is in `research/original/app/`; not installed here, so Helvetica is used, as in the 2008 PDF.
- SwiftUI refreshes grayed menu items only when their menu opens, so their keys stay dead: our commands are never gray.
- Dragging in a color picker makes an undo step per change.
- `research/original/` (unpacked old app, user guide text) is gitignored; `unpack_installer.py` and `catalog.m` rebuild it.
- The two updater DMGs have not been opened. Whether macOS 27 loads the 243 `.dfont` fonts is unknown.
- mac-build-kit's README project table has no row for this project (that file has the user's uncommitted edits).

## Waiting on the user
- The quarter-fold card printed and folded right (2026-12-24). Now trying the half-fold: does it fold right, and does the half-fold's inside come out the right way up on the back?
- Print a short banner: do the taped seams line up?
- Does dragging art onto the page work, and is the startup disk's space (20 GB free on 2026-12-23) a problem?
- Drag a border onto the page. The working app has not been driven since borders were added
  (the Mac was locked): run `research/drive_app.sh OUT` when it is unlocked.
- Import a few old calendars: is anything wrong or missing? (Projects imported before 2026-12-23 need importing again, for their clip art and headlines.)
- Print a calendar on both printers: is it in place, and is anything cut off at the edges?
- Whether to rename the project folder to `Fanfold` too (also `projects.txt`; best done between sessions).
- The app icon (folded printer paper with a pixel heart): keep it, or change something?
