#!/bin/bash
# Works the real app from inside: start screen, typing in days, undo, redo, save, inspector. For what the tests can't reach,
# because SwiftUI's DocumentGroup only exists in a running app. Builds a copy with Drive.swift added; the app itself has none of it.
# Opens windows for some seconds.   usage: research/drive_app.sh OUTPUT-FOLDER   (needs build/Fanfold.app from ./build.sh)
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT="$1"; mkdir -p "$OUT/src"; OUT="$(cd "$OUT" && pwd)"
cp -R "$ROOT/Package.swift" "$ROOT/Sources" "$ROOT/Tests" "$OUT/src/"
cp "$ROOT/research/Drive.swift" "$OUT/src/Sources/FanfoldApp/"
perl -0pi -e 's/struct FanfoldApp: App \{/struct FanfoldApp: App {\n    init() { Drive.start() }\n/' "$OUT/src/Sources/FanfoldApp/FanfoldApp.swift"
# The Open dialog can't be worked from inside, so in this copy the import takes a file named beforehand.
perl -0pi -e 's/guard panel.runModal\(\) == .OK else \{ return false \}\n\s*return open\(panel.urls, newDocument\)/return open([Drive.old], newDocument)/' \
  "$OUT/src/Sources/FanfoldApp/ImportCommand.swift"
OLD="$ROOT/TWPM/TWPM Calendar October 2008.psf"; rm -f "$OUT/October 2008.psf"; if [ -f "$OLD" ]; then cp "$OLD" "$OUT/October 2008.psf"; fi
swift build --package-path "$OUT/src" 2>&1 | grep -E 'error|complete' || true
BIN="$(swift build --package-path "$OUT/src" --show-bin-path)"
rm -rf "$OUT/drive.log" "$OUT/Drive.app" "$OUT/work.fanfold"; cp -R "$ROOT/build/Fanfold.app" "$OUT/Drive.app"
cp "$BIN/FanfoldApp" "$OUT/Drive.app/Contents/MacOS/FanfoldApp"
plutil -replace CFBundleIdentifier -string com.beatnik-bytes.Fanfold.drive "$OUT/Drive.app/Contents/Info.plist"
codesign --force -s - "$OUT/Drive.app" 2>/dev/null
"$BIN/fanfold-tool" new-calendar tall 2026 10 "$OUT/work.fanfold"
# Through open, so that it becomes the active app: menu keys don't work otherwise. -W waits for it to quit.
open -n -W --env DRIVE_OUT="$OUT" --env FANFOLD_TRACE=all --env DRIVE_ONLY="${DRIVE_ONLY:-}" --stdout "$OUT/drive.log" --stderr "$OUT/drive.log" \
  "$OUT/Drive.app" --args -ApplePersistenceIgnoreState YES &
OPENER=$!
for _ in $(seq 120); do sleep 1; kill -0 $OPENER 2>/dev/null || break; done
if kill -0 $OPENER 2>/dev/null; then pkill -f "$OUT/Drive.app/Contents/MacOS/FanfoldApp"; echo "stopped: took too long"; fi
grep -E '^(ok|FAIL|note)' "$OUT/drive.log" || cat "$OUT/drive.log"
"$BIN/fanfold-tool" info "$OUT/work.fanfold"
