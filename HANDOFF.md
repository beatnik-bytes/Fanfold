# Handoff (2026-12-23)

**Status:** M2 built: all 45 old Print Shop projects import with text, dates, colors and layout; their clip art is a blurry stand-in until M3 decodes it. Nothing tried on paper yet.

## Now
- Nothing running. The folder is still `Printshop` (as in mac-build-kit's `projects.txt`); only the app is called Fanfold.

## Done lately
- M2: `.psf` import (File > Import, the start sheet, `fanfold-tool import`), text with mixed looks, six-week grids, writing in neighboring
  days, line and outline thickness; document format version 3.
- 393f2a6 M1: month calendars, editor, printing, PDF export.

## Next
1. Fix what the user finds in M1 and M2.
2. M3: the clip-art decoder. It replaces the stand-ins cut from the preview (`drawArt` in `PrintShopImport.swift`); projects imported before
   then need importing again.
3. M4: headline shapes and stretching, then cards.

## Open leads
- Checks: `swift test` (Swift Testing for the library, XCTest for the canvas: Swift Testing's runner can quit with success partway when AppKit
  events stop the main run loop, so `run_tests` checks that both finished). `research/drive_app.sh OUT` works the real app from inside for
  about 30 seconds (all passed 2026-12-23); the app must stay in front, or its command-key checks fail. `research/import_all.sh OUT` imports and draws all 45.
  `research/compare_pdf.swift` compares words with the old PDFs: October 2008 has them all, about 4 points from their old places.
- Tests that hang at 0% CPU: threads asking macOS for a bold or italic font at the same moment sometimes never get an answer (2 of 12 runs).
  `TextLayout.font` now asks one at a time and remembers (30 of 30 runs pass); `research/repeat_tests.sh` counts hangs.
- Old-file scripts in `research/`: `psf.py` (tree, survey), `psf_story.py`, `psf_fonts.py`, `psf_objects.py`, `psf_calb.py`, `psf_heads.py`.
  Not handled: several looks inside one paragraph of a text box (no sample has it), drawn shapes, fancy borders.
- NewZurica, the old calendars' font, is in `research/original/app/`; not installed here, so Helvetica is used, as in the 2008 PDF.
- SwiftUI refreshes grayed menu items only when their menu opens, so their keys stay dead: our commands are never gray.
- Dragging in a color picker makes an undo step per change.
- Clip art: the uncompressed items (method byte 0) show the drawing commands; ASCII M/L/B/C with counts, 0x0e before an
  RGB color. The compressed ones have a block table after the 16-byte header; `grc_probe.py`'s reading of it adds up for only
  about 28% of GR04, so that reading is incomplete.
- `research/original/` (unpacked old app, user guide text) is gitignored; `unpack_installer.py` and `catalog.m` rebuild it.
- The two updater DMGs have not been opened. Whether macOS 27 loads the 243 `.dfont` fonts is unknown.
- mac-build-kit's README project table has no row for this project (that file has the user's uncommitted edits).

## Waiting on the user
- Import a few old calendars: is anything wrong or missing, apart from the clip art and curved headlines?
- Print a calendar on both printers: is it in place, and is anything cut off at the edges?
- Whether to rename the project folder to `Fanfold` too (also `projects.txt`; best done between sessions).
- An app icon, or a wish for one.
