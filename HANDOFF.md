# Handoff (2026-12-26)

**Status:** Cards, calendars, banners, the old app's art, designs and quotes work in the app and in tests; the retro look (pages as dots) is new. Quarter-fold and half-fold cards printed and folded right (2026-12-24); banners and calendars not tried on paper yet.

## Now
- The retro look is done and tested. `build/Fanfold.app` is current as of 63817a2 and open for the user to try.
- Nothing running. The folder is still `Printshop` (as in mac-build-kit's `projects.txt`); only the app is called Fanfold.

## Done lately
- 2027-01-02 Fanfold runs on macOS 15 now (it needed 26): only the gaps in the toolbar are for 26 alone. All tests pass here; not yet seen on macOS 15. `build.sh` 4 refuses an app that needs a macOS newer than 15 (the 2018 MacBook Pro's).
- 2027-01-02 US spelling throughout (names of other makers and Apple's API kept), and a `CLAUDE.md`. It builds; nothing works differently.
- Retro look (`Retro.swift`, `drawDots` in `PageRenderer`): in the inspector with nothing selected; three dot sizes, seven ribbons, patterns. Screen, PDF and
  paper alike; `fanfold-tool retro`. Document format version 12. Drawn offscreen, not tried in the running app or on paper.
- Pictures (and shapes, text boxes, groups) on a day of a calendar go with its date between month, week and day, and are hidden while it isn't shown
  (`DayPlace.swift`; every edit in `EditorView` passes through `followDays`). The user asked for it. A picture dropped on a day, or added with a day
  chosen, fits it. Things over 1.75 times a day's size stay with the page. Document format version 11.
- Day calendars: a row per hour (first and last hour, 12 or 24-hour clock) under an "All day" row, whose note is the one in the month and week. Document
  format version 10. Drawn offscreen, not tried in the running app.
- Year and week calendars (`CalendarGrid.swift`, was `MonthCalendar`; `CalendarSettings.swift`): one object that shows a year, a month or a week, with the
  notes by date, so they are the same in a month and its weeks. A tall week has a row per day, a wide one a column. Start step with a preview; Insert >
  Calendar. Document format version 9. Old projects only have month calendars. Drawn offscreen, not tried in the running app.
- Text boxes as tall as their text stay so when it gets smaller, and long quotes stay on the page (`changeText`, `keepOnPage`): the user had found
  white space above a quote after making its letters smaller.
- Insert > Quote or Verse (`QuoteLibrary.swift`, `QuoteChooser.swift`): the old app's 1,999, copied into the art folder with the rest; to a new box, in
  place of the chosen box's text, or at the cursor.
- Several objects at once (Shift-click, a box, Select All), align and distribute, groups (`Arranging.swift`; old projects' groups too), guides per panel,
  and edges that stick while resizing. Document format version 8. A group can't be resized or turned as one.
- The chooser: "Start From a Ready-Made Design" in the start sheet (`DesignStart.swift`, `DesignLibrary.swift`): 1,030 designs by kind and name.
- Old headlines with their curves, blends, outlines, shadows and downward writing; opacity, backdrops, hidden objects, cut-outs the right way up,
  banners as long as they were. All designs but one open. Median difference of the chooser's from their previews: 0.056. Document format version 7.
- Photos that old projects only name come from the copied art CD (`PhotoFolder.swift`), cut out along their outlines and mirrored where they were.
- Backgrounds (color, blend, picture; per card panel) and drawn shapes (`Fill.swift`, `DrawnShape.swift`), in the inspector, Insert > Shape and the
  toolbar; document format version 6. Imports have shapes, groups, blends, opacity, recolored art, the old order, and cards with their three panels.
- One Side at a Time printing for half-fold cards (`TwoSidedPrinting.swift`), the inside turned by default; banners no longer ask for two-sided
  printing (its test fails on the commit before).
- App icon: `Resources/Fanfold.icon`, drawn by `research/make_icon.py`, compiled by `build-config.sh`.
- 33315fb M7a: borders and lines (`Border.swift`, `PrintShopBorder.swift`) in the art library, on the page and in imports; document format version 5.
- 56d560a M5: banners across or down, tiled with overlap and cut marks (`Banner.swift`); the old bulletin-board banner imports on its three sheets again.
- 353ecc4 M4: greeting cards (`Imposition.swift`: panels, folds, sheets), headlines in 16 shapes (`Headline.swift`), View > Printed Sheets,
  document format version 4. October 2008's headline matches its PDF.
- 85de9aa M3: art library; its art is a copy in `~/Library/Application Support/Fanfold/Art` (871 MB with borders and designs, not in git or the DMG).
- cfa09f0 M2: `.psf` import (File > Import, the start sheet, `fanfold-tool import`), text with mixed looks, six-week grids, writing in neighboring
  days, line and outline thickness; document format version 3.

## Next
Agreed with the user 2026-12-24, in this order:
1. Done: backgrounds and drawn shapes. The controls are untried in the running app.
2. Done: ready-made designs. (`fanfold-tool check-designs FOLDER OUT ours`, `-c release`, measures them.)
3. Done: align, group, snap to guides.
4. Done: quotes and verses.
5. Done: year and week calendars.
6. Done: the retro look, first half of M6.
7. The other half: ESC/P output for the Panasonic, checked by drawing the bytes back. Fix what the user finds on paper first.

## Open leads
- Retro look: a dark day's own number isn't left out of its color (its note is), and light words over a dark picture aren't either.
- Designs still differ in: soft edges (`SFTV`), glows and shadows of pictures, textures in headlines, a "-" headline used as a line (too thick).
  `research/rmc_objects.py NAME` shows a design's objects, `rmc_banners.py` banner lengths.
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
  `border_uses.py` finds designs with borders. Not handled: several looks inside one paragraph of a text box (no sample has it).
- NewZurica, the old calendars' font, is in `research/original/app/`; not installed here, so Helvetica is used, as in the 2008 PDF.
- SwiftUI refreshes grayed menu items only when their menu opens, so their keys stay dead: our commands are never gray.
- Dragging in a color picker makes an undo step per change.
- `research/original/` (unpacked old app, user guide text) is gitignored; `unpack_installer.py` and `catalog.m` rebuild it.
- The two updater DMGs have not been opened. Whether macOS 27 loads the 243 `.dfont` fonts is unknown.
- mac-build-kit's README project table has no row for this project (that file has the user's uncommitted edits).

## Waiting on the user
- Try a year and a week calendar, and a long quote with smaller letters.
- Try the retro look, and print a page of it: are the dots sharp, and which size looks right?
- Try Shift-click, the Arrange menu, and dragging a guide. (A ready-made card looked okay to them, 2026-12-24.)
- Try Insert > Shape, and with nothing selected the Background part of the inspector.
- Quarter-fold and half-fold cards both print right (2026-12-24, the half-fold on the Dell, a side at a time with the inside turned, now the
  default). Not tried: the other half-fold direction (the one tried seems to have been wide), and the Epson.
- Print a short banner: do the taped seams line up?
- Does dragging art onto the page work, and is the startup disk's space (20 GB free on 2026-12-23) a problem?
- Drag a border onto the page. The working app has not been driven since borders were added
  (the Mac was locked): run `research/drive_app.sh OUT` when it is unlocked.
- Import a few old calendars: is anything wrong or missing? (Projects imported before 2026-12-23 need importing again, for their clip art and headlines.)
- Print a calendar on both printers: is it in place, and is anything cut off at the edges?
- Whether to rename the project folder to `Fanfold` too (also `projects.txt`; best done between sessions).
- The app icon (folded printer paper with a pixel heart): keep it, or change something?
