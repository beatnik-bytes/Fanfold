# Fanfold

A Mac app that makes cards, calendars, banners and signs, in the spirit of the 8-bit Print Shop. The app is called Fanfold; the folder is still `Printshop`.

The rules for every project are in `~/.claude/CLAUDE.md`. Read `HANDOFF.md` first. What follows is only this project's
part.

## Layout

- `Sources/FanfoldKit/`: the library (documents, drawing, imports). `Sources/FanfoldApp/`: the app.
  `Sources/fanfold-tool/`: the command-line tool.
- `PRD.md`: the design, what the old files turned out to hold, privacy and rights, and the milestones.
- `research/`: scripts for the old files, and checks. `TWPM/`, `Printshop/`, `Printshop Art/`: the old app, its art and old
  projects, not in git.

## Build and test

- `swift test` runs two sets, Swift Testing (the library) and XCTest (the canvas), and both must report that they
  finished: one can quit early and still succeed. `./build.sh` checks that; `research/test.sh` runs both at once.
- `research/drive_app.sh OUT` works the real app for about a minute. It opens windows: say so first. The Mac must be
  unlocked. `research/import_all.sh OUT` imports and draws all the old projects.

## This project's own rules

- The old app, its art and the user's private old projects are never committed (`PRD.md`, section 7). Never change them.
- Look fonts up through `TextLayout.withFonts` or `hasFamily`, never `NSFont` directly: macOS's font service can hang.
- A change to what a document holds raises the document format version, and older documents must still open.
- Ask before printing.
