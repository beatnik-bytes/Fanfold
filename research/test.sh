#!/bin/bash
# Builds everything, then runs the library's and the canvas's tests at the same time. Usage: test.sh
cd "$(dirname "$0")/.." || exit 1
log=$(mktemp -d); trap 'rm -rf "$log"' EXIT
swift build --build-tests > "$log/build" 2>&1 || { grep -E "error:" "$log/build" | cut -c1-300 | sort -u; exit 1; }
swift test --skip-build --filter FanfoldKitTests > "$log/kit" 2>&1 & kit=$!
swift test --skip-build --filter FanfoldAppTests > "$log/app" 2>&1 & app=$!
wait $kit; a=$?; wait $app; b=$?
grep -hE "✘|error:|Fatal|Test run with [1-9]|Executed [1-9]" "$log/kit" "$log/app" | cut -c1-400 | sort -u | head -40
exit $((a | b))
