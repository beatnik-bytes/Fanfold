#!/bin/bash
# Runs the library or canvas tests ROUNDS times, 4 at once, 2 minutes at most each, and counts passes, failures and hangs.
# Usage: repeat_tests.sh PACKAGE-FOLDER ROUNDS [FanfoldKitTests|FanfoldAppTests]
part="${3:-FanfoldKitTests}"
swift build --package-path "$1" --build-tests 2>&1 | grep -E 'error:|Build failed' && exit 1
logs="$(mktemp -d)"; pass=0; fail=0; hang=0
for _ in $(seq "$2"); do
  for k in 1 2 3 4; do
    (swift test --package-path "$1" --skip-build --filter "$part" > "$logs/$k" 2>&1 & run=$!
     for _ in $(seq 480); do sleep 0.25; kill -0 $run 2>/dev/null || exit 0; done
     # The runner is a child of swift test, and stays behind if only that is stopped.
     printf "\nHUNG\n" >> "$logs/$k"; pkill -9 -P $run; kill -9 $run 2>/dev/null) &
  done
  wait
  for k in 1 2 3 4; do
    if grep -q '^HUNG' "$logs/$k"; then hang=$((hang+1))
    elif grep -qE 'Test run with [1-9][0-9]* tests.* passed|Executed [1-9][0-9]* tests, with 0 failures' "$logs/$k"; then pass=$((pass+1))
    else fail=$((fail+1)); grep -E '✘|error:' "$logs/$k" | cut -c1-300 | head -5; fi
  done
done
rm -rf "$logs"; echo "passed $pass, failed $fail, hung $hang"
