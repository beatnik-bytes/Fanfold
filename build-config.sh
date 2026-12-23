# build-config.sh: Fanfold's part of ./build.sh (the shared Mac build; ./build.sh --help).
# The version is the one in Resources/Info.plist; the build number is the commit count.

APP_NAME="Fanfold"
SIGNING=adhoc

# Both test runners must report a finished run: one that quits early can still exit with success.
run_tests() {
  local log; log="$(mktemp)"
  swift test --package-path "$ROOT" 2>&1 | tee "$log"
  if ! grep -q 'Test run with [1-9][0-9]* tests.* passed' "$log" || ! grep -Eq 'Executed [1-9][0-9]* tests, with 0 failures' "$log"; then
    rm -f "$log"; echo "the tests did not all finish" >&2; return 1
  fi
  rm -f "$log"
}

build_app() {
  swiftpm_build "$ROOT" FanfoldApp
  new_bundle
  cp "$SWIFT_BIN_DIR/FanfoldApp" "$APP/Contents/MacOS/FanfoldApp"
  cp Resources/Info.plist "$APP/Contents/Info.plist"
  build_number_from_git "$APP/Contents/Info.plist"
}

clean_project() { rm -rf .build; }
