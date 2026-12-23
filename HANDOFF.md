# Handoff (2026-12-23)

**Status:** M0 done, named Fanfold and on GitHub: an empty document app that builds, opens projects and passes its tests; M1 (editor and month calendar) is next.

## Now
- Nothing running. The folder is still `Printshop` (as in mac-build-kit's `projects.txt`); only the app was renamed.

## Done lately
- Renamed to Fanfold: targets, bundle ID, `.fanfold` extension and its type identifier, `FANFOLD_TRACE`, `fanfold-tool`.
  Took in mac-build-kit's `build.sh` version 3. Remote: `git@github.com:beatnik-bytes/Fanfold.git`.
- Art CD compared with `Printshop Art/`: same files by name and size (Finder files aside), `COLLEXNS2` empty on both.
- 5344735 Design, M0 app, tests, format research scripts.

## Next
1. M1: objects in the model, canvas, text, images, month calendar, printing (tested on the user's laser and inkjet).
2. M2: `.psf` import.

## Open leads
- Saving from the app's own File menu has not been tried by hand; the reading and writing code is tested.
- Clip art: the uncompressed items (method byte 0) show the drawing commands; ASCII M/L/B/C with counts, 0x0e before an
  RGB color. The compressed ones have a block table after the 16-byte header; `grc_probe.py`'s reading of it adds up for only
  about 28% of GR04, so that reading is incomplete.
- `research/original/` (unpacked old app, user guide text) is gitignored; `unpack_installer.py` and `catalog.m` rebuild it.
- The two updater DMGs have not been opened.
- Whether macOS 27 loads the 243 `.dfont` fonts.
- mac-build-kit's README project table has no row for this project (that file has the user's uncommitted edits).

## Waiting on the user
- Whether to rename the project folder to `Fanfold` too (also `projects.txt`; best done between sessions).
- An app icon, or a wish for one.
