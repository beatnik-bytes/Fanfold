# build-config.sh: Printshop's part of ./build.sh (the shared Mac build; ./build.sh --help).
# The version is the one in Resources/Info.plist; the build number is the commit count.

APP_NAME="Printshop"
SIGNING=adhoc

run_tests() { swift test --package-path "$ROOT"; }

build_app() {
  swiftpm_build "$ROOT" PrintshopApp
  new_bundle
  cp "$SWIFT_BIN_DIR/PrintshopApp" "$APP/Contents/MacOS/PrintshopApp"
  cp Resources/Info.plist "$APP/Contents/Info.plist"
  build_number_from_git "$APP/Contents/Info.plist"
}

clean_project() { rm -rf .build; }
