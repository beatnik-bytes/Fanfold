#!/bin/bash
# Runs the library tests N times, 40 s at most each, and counts passes, failures and hangs. Usage: repeat_tests.sh PACKAGE-FOLDER N
swift build --package-path "$1" --build-tests 2>&1 | grep -E 'error:|Build failed' && exit 1
pass=0; fail=0; hang=0
for _ in $(seq "$2"); do
  log="$(mktemp)"; swift test --package-path "$1" --skip-build --filter FanfoldKitTests > "$log" 2>&1 & run=$!
  for _ in $(seq 80); do sleep 0.5; kill -0 $run 2>/dev/null || break; done
  if kill -0 $run 2>/dev/null; then hang=$((hang+1)); pkill -9 -P $run; kill -9 $run 2>/dev/null; wait $run 2>/dev/null
  elif grep -q 'Test run with .* passed' "$log"; then pass=$((pass+1)); else fail=$((fail+1)); grep '✘' "$log" | head -5; fi
  rm -f "$log"
done
echo "passed $pass, failed $fail, hung $hang"
