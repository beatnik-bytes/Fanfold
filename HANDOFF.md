# Handoff (2026-12-23)

**Status:** M1 built: a month calendar can be made, written in, decorated with text and pictures, saved and printed; not yet tried on paper. M2 (importing the old `.psf` projects) is next.

## Now
- Nothing running. The folder is still `Printshop` (as in mac-build-kit's `projects.txt`); only the app is called Fanfold.

## Done lately
- M1: objects on the page, calendar, editor, inspector, menus, printing, PDF export; document format version 2.
- 717e0d6 Renamed to Fanfold; remote `git@github.com:beatnik-bytes/Fanfold.git`.

## Next
1. Fix what the user finds when trying M1 and printing on the laser and inkjet.
2. M2: `.psf` import. Day text there is RTF with mixed styles; our text has one style per box or day, so the model needs
   runs of styled text first.

## Open leads
- Checks: `swift test` (30 in Swift Testing, 11 canvas tests in XCTest: Swift Testing's runner can quit with success partway when
  AppKit events stop the main run loop, so `run_tests` also checks that both finished). `research/drive_app.sh OUT` works the
  real app from inside (undo, save, menus, print panel); it opens windows for about 20 seconds.
- SwiftUI refreshes grayed menu items only when their menu opens, so their keys stay dead: our commands are never gray.
- Dragging in a color picker makes an undo step per change.
- Clip art: the uncompressed items (method byte 0) show the drawing commands; ASCII M/L/B/C with counts, 0x0e before an
  RGB color. The compressed ones have a block table after the 16-byte header; `grc_probe.py`'s reading of it adds up for only
  about 28% of GR04, so that reading is incomplete.
- `research/original/` (unpacked old app, user guide text) is gitignored; `unpack_installer.py` and `catalog.m` rebuild it.
- The two updater DMGs have not been opened. Whether macOS 27 loads the 243 `.dfont` fonts is unknown.
- mac-build-kit's README project table has no row for this project (that file has the user's uncommitted edits).

## Waiting on the user
- Try M1, and print a calendar on both printers: is it in place, and is anything cut off at the edges?
- Whether to rename the project folder to `Fanfold` too (also `projects.txt`; best done between sessions).
- An app icon, or a wish for one.
