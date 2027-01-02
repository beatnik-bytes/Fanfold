#!/bin/bash
# build.sh: builds this project's Mac app and, on request, a DMG to install it from.
#
# Every project has this same script with the same options (mac-build-kit, version 4); what is particular to
# the project (its app's name, how it is compiled and bundled, its signing default) is in build-config.sh
# beside it. Don't edit this copy: change the master in mac-build-kit and run its sync.sh.
#
# Usage: ./build.sh [options] [target ...]
#
#   (no options)    build the app into build/
#   --dmg           also make build/<App>-<version>-<build>.dmg (or <App>-<version>.dmg when the build number
#                   is the version): the app beside an Applications link,
#                   to install by dragging
#   --install       copy the app into /Applications
#   --open          open the app when done
#   --sign          sign with your Developer ID Application certificate (hardened runtime, secure timestamp)
#   --adhoc         sign ad hoc (no certificate: runs on this Mac; on other Macs Gatekeeper blocks it)
#   --notarize      have Apple notarize the app (or the DMG, with --dmg) and staple the ticket, so it opens
#                   on any Mac without a Gatekeeper warning; implies --sign
#   --release       the same as --sign --notarize --dmg
#   --arch ARCH     arm64 (Apple Silicon only), x86_64 (Intel only) or universal (both); without it, the
#                   architecture of the Mac it is built on. The app is build/<App>.app whichever it is; an x86_64
#                   or universal DMG has that added to its name, on either kind of Mac
#   --skip-tests    skip the project's tests, for projects whose build runs them
#   --clean         delete this script's earlier output (and the project's build cache) first
#   --list          list the targets, for projects with more than one app
#   -h, --help      show this help
#
# Without --sign or --adhoc the project's default applies (SIGNING in build-config.sh):
#   adhoc         ad hoc unless --sign
#   auto          the Developer ID when the keychain has one, else ad hoc
#   developer-id  always the Developer ID
#
# Environment:
#   SIGN_IDENTITY   the identity to sign with (a name or SHA-1, as `security find-identity -v -p codesigning`
#                   lists them), when the keychain has several Developer IDs; "-" means ad hoc
#   NOTARY_PROFILE  the notarytool keychain profile (default "notary", shared by every project). Save it once,
#                   with an app-specific password from account.apple.com:
#                     xcrun notarytool store-credentials <profile> --apple-id <Apple ID> --team-id <team ID>
set -euo pipefail

KIT_VERSION=4
OLDEST_MACOS=15   # every app must run on this macOS: the last one for the 2018 MacBook Pro
ROOT="$(cd "$(dirname "$0")" && pwd)"
cd "$ROOT"
BUILD_DIR="$ROOT/build"
WORK_DIR="$BUILD_DIR/.build-sh"
PB=/usr/libexec/PlistBuddy

usage() { sed -n '2,/^set -euo/p' "$0" | sed '$d' | sed 's/^# \{0,1\}//'; }
die() { echo "error: $*" >&2; exit 1; }
step() { echo "▶ $*"; }

# ── Helpers for build-config.sh ──────────────────────────────────────────────────────────────────────────

# native_arch: this Mac's own architecture. (In a terminal running under Rosetta, uname says x86_64 on Apple
# Silicon too; hw.optional.arm64 tells them apart, and doesn't exist on an Intel Mac.)
native_arch() {
  if [ "$(uname -m)" = arm64 ] || [ "$(sysctl -n hw.optional.arm64 2>/dev/null || true)" = 1 ]; then echo arm64
  else echo x86_64; fi
}

# arch_names: the architectures of $ARCH, as lipo and xcodebuild's ARCHS name them.
arch_names() { if [ "$ARCH" = universal ]; then echo "arm64 x86_64"; else echo "$ARCH"; fi; }

# swiftpm_build PACKAGE_DIR PRODUCT...: release-builds the products (for $ARCH), then sets SWIFT_BIN_DIR.
swiftpm_build() {
  local pkg="$1"; shift
  local flags=() a product
  for a in $(arch_names); do flags+=(--arch "$a"); done
  for product in "$@"; do
    swift build --package-path "$pkg" -c release --product "$product" "${flags[@]}"
  done
  SWIFT_BIN_DIR="$(swift build --package-path "$pkg" -c release "${flags[@]}" --show-bin-path)"
}

# new_bundle: an empty $APP (Contents/MacOS, Contents/Resources), replacing any earlier one.
new_bundle() {
  rm -rf "$APP"
  mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
}

# build_number_from_git PLIST: sets CFBundleVersion to the commit count, so every commit's build differs.
build_number_from_git() {
  local count
  count="$(git -C "$ROOT" rev-list --count HEAD 2>/dev/null)" || return 0
  "$PB" -c "Set :CFBundleVersion $count" "$1"
}

# codesign_file PATH [codesign options]: signs one file (a command-line tool, say) as the app is signed.
codesign_file() {
  local path="$1" out; shift
  if [ "$SIGN_IDENTITY" = "-" ]; then
    out="$(codesign --force --sign - "$@" "$path" 2>&1)" || { echo "$out" >&2; return 1; }
  else
    out="$(codesign --force --options runtime --timestamp --sign "$SIGN_IDENTITY" "$@" "$path" 2>&1)" \
      || { echo "$out" >&2; return 1; }
  fi
}

# ── Options ──────────────────────────────────────────────────────────────────────────────────────────────

DMG=0; INSTALL=0; OPEN=0; NOTARIZE=0; CLEAN=0; LIST=0; SKIP_TESTS="${SKIP_TESTS:-}"; SIGN_CHOICE=""
NATIVE_ARCH="$(native_arch)"; ARCH="$NATIVE_ARCH"
REQUESTED=()
while [ $# -gt 0 ]; do
  case "$1" in
    --dmg) DMG=1 ;;
    --install) INSTALL=1 ;;
    --open) OPEN=1 ;;
    --sign) SIGN_CHOICE=developer-id ;;
    --adhoc) SIGN_CHOICE=adhoc ;;
    --notarize) NOTARIZE=1 ;;
    --release) NOTARIZE=1; DMG=1 ;;
    --arch) [ $# -ge 2 ] || die "--arch needs arm64, x86_64 or universal"; ARCH="$2"; shift ;;
    --arch=*) ARCH="${1#*=}" ;;
    --skip-tests) SKIP_TESTS=1 ;;
    --clean) CLEAN=1 ;;
    --list) LIST=1 ;;
    -h|--help) usage; exit 0 ;;
    -*) echo "error: unknown option $1" >&2; echo "Try ./build.sh --help" >&2; exit 2 ;;
    *) REQUESTED+=("$1") ;;
  esac
  shift
done

# ── The project's configuration ──────────────────────────────────────────────────────────────────────────

[ -f "$ROOT/build-config.sh" ] || die "no build-config.sh beside build.sh"
APP_NAME=""; SIGNING=adhoc; NOTARY_PROFILE_DEFAULT="notary"; ENTITLEMENTS=""
TARGETS=""; DEFAULT_TARGETS=""; SELF_SIGNED=0
# shellcheck source=/dev/null
. "$ROOT/build-config.sh"
case "$ARCH" in arm64|x86_64|universal) ;; *) die "--arch takes arm64, x86_64 or universal" ;; esac
declare -F build_app > /dev/null || die "build-config.sh doesn't define build_app"
export ROOT BUILD_DIR WORK_DIR SKIP_TESTS ARCH NATIVE_ARCH

if [ "$LIST" = 1 ]; then
  if [ -n "$TARGETS" ]; then echo "$TARGETS" | tr ' ' '\n'; else echo "(one app: $APP_NAME)"; fi
  exit 0
fi

if [ -n "$TARGETS" ]; then
  if [ ${#REQUESTED[@]} -eq 0 ]; then
    read -r -a REQUESTED <<< "${DEFAULT_TARGETS:-$TARGETS}"
  fi
  for t in "${REQUESTED[@]}"; do
    case " $TARGETS " in *" $t "*) ;; *) die "unknown target \"$t\" (targets: $TARGETS)" ;; esac
  done
else
  [ ${#REQUESTED[@]} -eq 0 ] || die "this project has one app; it takes no target (got ${REQUESTED[*]})"
  REQUESTED=("")
fi

# ── Signing identity and notarization credentials, checked before any building ───────────────────────────

developer_ids() {
  security find-identity -v -p codesigning 2>/dev/null \
    | sed -n 's/.*"\(Developer ID Application: .*\)"$/\1/p' | sort -u || true
}

MODE="${SIGN_CHOICE:-$SIGNING}"
[ "$NOTARIZE" = 1 ] && [ "$SIGN_CHOICE" = adhoc ] && die "--notarize needs a Developer ID signature, not --adhoc"
[ "$NOTARIZE" = 1 ] && MODE=developer-id
if [ "${SIGN_IDENTITY:-}" = "-" ]; then
  if [ "$SIGN_CHOICE" = developer-id ] || [ "$NOTARIZE" = 1 ]; then
    die "SIGN_IDENTITY=- (ad hoc) conflicts with --sign/--notarize"
  fi
  MODE=adhoc
fi
case "$MODE" in
  adhoc) SIGN_IDENTITY="-" ;;
  auto|developer-id)
    if [ -n "${SIGN_IDENTITY:-}" ]; then
      security find-identity -v -p codesigning | grep -qF "$SIGN_IDENTITY" \
        || die "no signing identity matching \"$SIGN_IDENTITY\" in the keychain"
    else
      IDS="$(developer_ids)"
      case "$(printf '%s' "$IDS" | grep -c . || true)" in
        0)
          [ "$MODE" = developer-id ] && die "no Developer ID Application certificate in the keychain (Xcode > Settings > Accounts > Manage Certificates), or use --adhoc"
          SIGN_IDENTITY="-" ;;
        1) SIGN_IDENTITY="$IDS" ;;
        *) printf '%s\n' "$IDS" >&2; die "several Developer ID Application identities: choose one with SIGN_IDENTITY=…" ;;
      esac
    fi ;;
  *) die "build-config.sh: SIGNING must be adhoc, auto or developer-id (is \"$SIGNING\")" ;;
esac
export SIGN_IDENTITY

NOTARY_PROFILE="${NOTARY_PROFILE:-$NOTARY_PROFILE_DEFAULT}"
export NOTARY_PROFILE NOTARIZE
if [ "$NOTARIZE" = 1 ]; then
  [ -n "$NOTARY_PROFILE" ] || die "no notary profile: set NOTARY_PROFILE"
  # Asked of notarytool itself (a read-only request to Apple): it may keep the profile in the data protection
  # keychain, where `security find-generic-password` can't see it.
  if ! xcrun notarytool history --keychain-profile "$NOTARY_PROFILE" > /dev/null 2>&1; then
    echo "error: notarytool can't use a profile \"$NOTARY_PROFILE\" (not saved, or no network). Save it once (an app-specific" >&2
    echo "password from account.apple.com; your team ID is in the certificate's name):" >&2
    echo "  xcrun notarytool store-credentials $NOTARY_PROFILE --apple-id <Apple ID> --team-id <team ID>" >&2
    exit 1
  fi
fi

if [ "$SIGN_IDENTITY" = "-" ]; then SIGNED_WITH="ad hoc"; else SIGNED_WITH="$SIGN_IDENTITY"; fi

# ── Steps ────────────────────────────────────────────────────────────────────────────────────────────────

# Signs the app's nested code first (deepest first), then the app, with ENTITLEMENTS; with none given, the
# entitlements the app was already signed with (an Xcode build's) are kept, less get-task-allow.
sign_app() {
  local app="$1" ents="$ENTITLEMENTS" main f
  xattr -cr "$app"   # Finder info and quarantine flags make codesign refuse the bundle
  if [ -z "$ents" ] && codesign -d --entitlements - --xml "$app" > "$WORK_DIR/entitlements.plist" 2>/dev/null \
      && [ -s "$WORK_DIR/entitlements.plist" ]; then
    "$PB" -c "Delete :com.apple.security.get-task-allow" "$WORK_DIR/entitlements.plist" 2>/dev/null || true
    ents="$WORK_DIR/entitlements.plist"
  fi
  main="$app/Contents/MacOS/$("$PB" -c "Print :CFBundleExecutable" "$app/Contents/Info.plist")"
  # Nested Mach-O files (libraries, helper tools), then nested bundles; each deepest first.
  find "$app/Contents" -type f \( -name '*.dylib' -o -name '*.so' -o -perm -0100 \) ! -path "$main" -print \
    | awk -F/ '{print NF "\t" $0}' | sort -rn | cut -f2- \
    | while IFS= read -r f; do
        if file -b "$f" | grep -q 'Mach-O'; then codesign_file "$f"; fi
      done
  find "$app/Contents" -type d \( -name '*.framework' -o -name '*.app' -o -name '*.xpc' -o -name '*.appex' \) -print \
    | awk -F/ '{print NF "\t" $0}' | sort -rn | cut -f2- \
    | while IFS= read -r f; do codesign_file "$f"; done
  if [ -n "$ents" ]; then codesign_file "$app" --entitlements "$ents"; else codesign_file "$app"; fi
}

# Every executable and library in the app must be built for $ARCH, no less and no more.
check_archs() {
  local app="$1" want f have bad=0
  want="$(arch_names)"
  while IFS= read -r f; do
    have="$(lipo -archs "$f" 2>/dev/null)" || continue   # not a Mach-O file
    have="$(echo "$have" | tr ' ' '\n' | sed '/^$/d' | sort | xargs)"
    [ "$have" = "$want" ] || { echo "  ${f#"$app"/}: $have" >&2; bad=1; }
  done < <(find "$app/Contents" -type f \( -name '*.dylib' -o -name '*.so' -o -perm -0100 \))
  [ "$bad" = 0 ] || die "$app isn't built for $want throughout (above: the files that differ)"
}

# Every executable and library in the app, and the app itself, must run on macOS $OLDEST_MACOS.
check_macos() {
  local app="$1" f have bad=0
  have="$("$PB" -c "Print :LSMinimumSystemVersion" "$app/Contents/Info.plist" 2>/dev/null || true)"
  if [ -n "$have" ] && [ "${have%%.*}" -gt "$OLDEST_MACOS" ]; then echo "  Info.plist: macOS $have" >&2; bad=1; fi
  while IFS= read -r f; do
    lipo -archs "$f" > /dev/null 2>&1 || continue   # not a Mach-O file
    for have in $(vtool -show-build "$f" 2>/dev/null \
        | awk '/LC_VERSION_MIN_MACOSX/ { old = 1 } $1 == "minos" || (old && $1 == "version") { print $2; old = 0 }' | sort -u); do
      [ "${have%%.*}" -le "$OLDEST_MACOS" ] || { echo "  ${f#"$app"/}: macOS $have" >&2; bad=1; }
    done
  done < <(find "$app/Contents" -type f \( -name '*.dylib' -o -name '*.so' -o -perm -0100 \))
  [ "$bad" = 0 ] || die "$app needs a newer macOS than $OLDEST_MACOS (above: what does)"
}

check_signature() {
  local app="$1" info
  codesign --verify --deep --strict "$app" || die "$app fails signature verification"
  if [ "$SIGN_IDENTITY" != "-" ]; then
    info="$(codesign -dvv "$app" 2>&1)"
    grep -q '^Authority=Developer ID Application' <<< "$info" || die "$app isn't signed by a Developer ID"
    grep -qE 'flags=0x[0-9a-f]+\([^)]*runtime' <<< "$info" || die "$app lacks the hardened runtime"
    grep -q '^Timestamp=' <<< "$info" || die "$app has no secure timestamp"
  fi
}

# notarize FILE: submits FILE to Apple's notary service and waits; stops with Apple's log unless accepted.
notarize() {
  local result="$WORK_DIR/notary.json" status id
  step "Notarizing $(basename "$1") (usually a few minutes)…"
  xcrun notarytool submit "$1" --keychain-profile "$NOTARY_PROFILE" --wait --output-format json > "$result" || true
  status="$(plutil -extract status raw -o - "$result" 2>/dev/null || echo unknown)"
  if [ "$status" != Accepted ]; then
    id="$(plutil -extract id raw -o - "$result" 2>/dev/null || true)"
    cat "$result" >&2
    [ -n "$id" ] && xcrun notarytool log "$id" --keychain-profile "$NOTARY_PROFILE" >&2
    die "notarization of $(basename "$1") ended \"$status\""
  fi
}

check_gatekeeper() {   # check_gatekeeper exec|open FILE
  local out
  if [ "$1" = exec ]; then out="$(spctl -a -t exec -vv "$2" 2>&1 || true)"
  else out="$(spctl -a -t open --context context:primary-signature -vv "$2" 2>&1 || true)"; fi
  grep -q 'source=Notarized Developer ID' <<< "$out" || { echo "$out" >&2; die "Gatekeeper doesn't accept $2"; }
}

standard_dmg() {
  local app="$1" version="$2" stage="$WORK_DIR/dmg"
  rm -rf "$stage" "$DMG_PATH"
  mkdir -p "$stage"
  ditto "$app" "$stage/$APP_NAME.app"
  ln -s /Applications "$stage/Applications"
  hdiutil create -quiet -ov -volname "$APP_NAME $version" -srcfolder "$stage" -fs HFS+ -format UDZO "$DMG_PATH"
  rm -rf "$stage"
  hdiutil verify -quiet "$DMG_PATH"
  if [ "$SIGN_IDENTITY" != "-" ]; then codesign --force --sign "$SIGN_IDENTITY" --timestamp "$DMG_PATH"; fi
  if [ "$NOTARIZE" = 1 ]; then
    notarize "$DMG_PATH"
    xcrun stapler staple -q "$DMG_PATH"
    check_gatekeeper open "$DMG_PATH"
    # Apple's ticket covers the app inside too: staple it to build/'s copy, for --install.
    xcrun stapler staple -q "$app" 2>/dev/null || true
  fi
}

build_target() {
  local target="$1" plist version build
  if declare -F configure_target > /dev/null; then configure_target "$target"; fi
  [ -n "$APP_NAME" ] || die "build-config.sh sets no APP_NAME${target:+ for $target}"
  APP="$BUILD_DIR/$APP_NAME.app"
  export APP APP_NAME TARGET="$target"

  if [ "$CLEAN" = 1 ]; then
    step "Cleaning ${target:-$APP_NAME}…"
    rm -rf "$APP" "$BUILD_DIR/${APP_NAME// /-}"-*.dmg
    if declare -F clean_project > /dev/null; then clean_project; fi
  fi

  if [ -z "$SKIP_TESTS" ] && declare -F run_tests > /dev/null; then
    step "Testing…"
    run_tests
  fi

  step "Building $APP_NAME ($ARCH)…"
  build_app
  [ -d "$APP" ] || die "build_app made no $APP"
  check_archs "$APP"
  check_macos "$APP"

  if [ "$SELF_SIGNED" = 1 ]; then
    step "Signed by the project's build ($SIGNED_WITH)"
  else
    step "Signing ($SIGNED_WITH)…"
    sign_app "$APP"
  fi
  check_signature "$APP"

  plist="$APP/Contents/Info.plist"
  version="$("$PB" -c "Print :CFBundleShortVersionString" "$plist" 2>/dev/null || echo 0)"
  build="$("$PB" -c "Print :CFBundleVersion" "$plist" 2>/dev/null || echo 0)"
  DMG_PATH=""

  if [ "$DMG" = 1 ]; then
    local suffix=""
    if [ "$ARCH" != arm64 ]; then suffix="-$ARCH"; fi
    if [ "$build" = "$version" ]; then DMG_PATH="$BUILD_DIR/${APP_NAME// /-}-$version$suffix.dmg"
    else DMG_PATH="$BUILD_DIR/${APP_NAME// /-}-$version-$build$suffix.dmg"; fi
    export DMG_PATH
    step "Making the DMG…"
    if declare -F make_dmg > /dev/null; then make_dmg; else standard_dmg "$APP" "$version"; fi
    [ -f "$DMG_PATH" ] || die "no DMG at $DMG_PATH"
  elif [ "$NOTARIZE" = 1 ]; then
    local zip="$WORK_DIR/$APP_NAME.zip"
    rm -f "$zip"
    ditto -c -k --keepParent "$APP" "$zip"
    notarize "$zip"
    rm -f "$zip"
    xcrun stapler staple -q "$APP"
    check_gatekeeper exec "$APP"
  fi

  if [ "$INSTALL" = 1 ]; then
    if pgrep -f "/Applications/$APP_NAME.app/Contents/MacOS/" > /dev/null; then
      die "/Applications/$APP_NAME.app is running: quit it, then install again"
    fi
    step "Installing in /Applications…"
    rm -rf "/Applications/$APP_NAME.app"
    ditto "$APP" "/Applications/$APP_NAME.app"
  fi

  local notarized=""
  if [ "$NOTARIZE" = 1 ]; then notarized=", notarized"; fi
  SUMMARY+=("$APP_NAME $version (build $build, $ARCH), signed $SIGNED_WITH$notarized")
  SUMMARY+=("  app: $APP")
  if [ -n "$DMG_PATH" ]; then SUMMARY+=("  dmg: $DMG_PATH"); fi
  if [ "$INSTALL" = 1 ]; then SUMMARY+=("  installed: /Applications/$APP_NAME.app"); fi
  if [ "$OPEN" = 1 ]; then
    if [ "$INSTALL" = 1 ]; then open "/Applications/$APP_NAME.app"; else open "$APP"; fi
  fi
}

# On the way out, the project's cleanup_project (if any) puts back what build_app changed; a failure says so.
on_exit() {
  local status=$?
  if declare -F cleanup_project > /dev/null; then cleanup_project || true; fi
  if [ "$status" -ne 0 ]; then echo "✗ build.sh failed (exit $status)" >&2; fi
}
trap on_exit EXIT

mkdir -p "$BUILD_DIR" "$WORK_DIR"
SUMMARY=()
for t in "${REQUESTED[@]}"; do build_target "$t"; done
rm -rf "$WORK_DIR"

echo
printf '%s\n' "${SUMMARY[@]}"
if [ "$SIGN_IDENTITY" = "-" ] && [ "$DMG" = 1 ]; then
  echo "(Ad hoc signed: on another Mac, Gatekeeper blocks the first launch. ./build.sh --release avoids that.)"
fi
