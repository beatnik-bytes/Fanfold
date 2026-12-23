# Handoff (2026-12-22)

**Status:** M0 done: an empty document app builds with the shared build.sh, opens projects and passes its tests; M1 (editor and month calendar) is next.

## Now
- Nothing running. No git remote yet, so nothing is pushed.

## Done lately
- First commit: design (`PRD.md`), M0 app, `PrintshopKit`, `printshop-tool`, tests, format research scripts.
- mac-build-kit: `Printshop` added to `projects.txt`. Its README's project table has no row for it yet (that file has the
  user's uncommitted edits).

## Next
1. User picks a name. Rename before real documents exist: it touches the bundle ID, the `.printshop` extension and its
   type identifier (`Resources/Info.plist`, `PrintshopApp.swift`), and `APP_NAME`.
2. M1: objects in the model, canvas, text, images, month calendar, printing.
3. Copy the art CD into `Printshop Art/` when it is mounted, and index `COLLEXNS2`.

## Open leads
- Saving from the app's own File menu has not been tried by hand; the reading and writing code is tested.
- Clip art: the uncompressed items (method byte 0) show the drawing commands; ASCII M/L/B/C with counts, 0x0e before an
  RGB color. The compressed ones have a block table after the 16-byte header; `grc_probe.py`'s reading of it adds up for only
  about 28% of GR04, so that reading is incomplete.
- `research/original/` (unpacked old app, user guide text) is gitignored; `unpack_installer.py` and `catalog.m` rebuild it.
- The two updater DMGs have not been opened.
- Whether macOS 27 loads the 243 `.dfont` fonts.

## Waiting on the user
- The app's name; an app icon follows from it.
- An empty private GitHub repository to push to (`gh` is not installed here).
- The art CD in a drive; the Panasonic's exact model (KX-P….) and whether it still exists.
