#!/usr/bin/env bash
set -euo pipefail

source "$(dirname "${BASH_SOURCE[0]}")/lib/common.sh"

[[ $# -ge 1 ]] || fail "usage: verify-dmg.sh <dmg> [--signed]"
DMG="$1"
REQUIRE_SIGNED=false
if [[ "${2:-}" == "--signed" ]]; then
  REQUIRE_SIGNED=true
fi
[[ -f "$DMG" ]] || fail "dmg not found: $DMG"

MOUNT_POINT="$(mktemp -d)"

cleanup() {
  hdiutil detach "$MOUNT_POINT" -quiet -force >/dev/null 2>&1 || true
  rmdir "$MOUNT_POINT" 2>/dev/null || true
}
trap cleanup EXIT

assert_contents() {
  [[ -d "$MOUNT_POINT/$APP_NAME.app" ]] || fail "$APP_NAME.app is missing from the dmg"
  [[ -f "$MOUNT_POINT/$APP_NAME.app/Contents/Info.plist" ]] || fail "$APP_NAME.app has no Info.plist"
  [[ -L "$MOUNT_POINT/Applications" ]] || fail "Applications symlink is missing from the dmg"
  [[ "$(readlink "$MOUNT_POINT/Applications")" == "/Applications" ]] || fail "Applications does not point to /Applications"
}

assert_signed_and_notarized() {
  codesign --verify --deep --strict "$MOUNT_POINT/$APP_NAME.app"
  xcrun stapler validate "$DMG"
  spctl --assess --type open --context context:primary-signature --verbose "$DMG"
}

hdiutil attach "$DMG" -readonly -nobrowse -noautoopen -mountpoint "$MOUNT_POINT" -quiet
assert_contents
if [[ "$REQUIRE_SIGNED" == true ]]; then
  assert_signed_and_notarized
fi
log "dmg ok: $DMG"
