#!/usr/bin/env bash
set -euo pipefail

source "$(dirname "${BASH_SOURCE[0]}")/lib/common.sh"

readonly VOLUME_NAME="$APP_NAME"
readonly WINDOW_BOUNDS="200, 120, 860, 520"
readonly ICON_SIZE=128
readonly APP_POSITION="180, 200"
readonly APPLICATIONS_POSITION="480, 200"

usage() {
  echo "usage: build-dmg.sh <app> <output.dmg> [--no-layout]" >&2
  exit 64
}

[[ $# -ge 2 ]] || usage
APP_PATH="$1"
OUTPUT="$2"
APPLY_LAYOUT=true
if [[ "${3:-}" == "--no-layout" ]]; then
  APPLY_LAYOUT=false
fi

ROOT="$(repo_root)"
WORK="$(mktemp -d)"
STAGING="$WORK/staging"
READ_WRITE_DMG="$WORK/$APP_NAME-rw.dmg"
DEVICE=""

cleanup() {
  if [[ -n "$DEVICE" ]]; then
    hdiutil detach "$DEVICE" -force -quiet >/dev/null 2>&1 || true
  fi
  rm -rf "$WORK"
}
trap cleanup EXIT

stage_contents() {
  mkdir -p "$STAGING/.background"
  ditto "$APP_PATH" "$STAGING/$APP_NAME.app"
  ln -s /Applications "$STAGING/Applications"
  if [[ -f "$ROOT/Design/dmg-background.png" ]]; then
    cp "$ROOT/Design/dmg-background.png" "$STAGING/.background/background.png"
  fi
}

create_compressed_image() {
  mkdir -p "$(dirname "$OUTPUT")"
  rm -f "$OUTPUT"
  hdiutil create -volname "$VOLUME_NAME" -srcfolder "$STAGING" -fs HFS+ -format UDZO -imagekey zlib-level=9 -ov "$OUTPUT" >/dev/null
}

attach_read_write_image() {
  [[ ! -d "/Volumes/$VOLUME_NAME" ]] || fail "eject /Volumes/$VOLUME_NAME before building the DMG"
  DEVICE="$(hdiutil attach "$READ_WRITE_DMG" -readwrite -noverify -noautoopen | awk '/^\/dev\// {print $1; exit}')"
  [[ -n "$DEVICE" ]] || fail "could not attach the read-write image"
}

apply_finder_layout() {
  osascript <<APPLESCRIPT
tell application "Finder"
  tell disk "$VOLUME_NAME"
    open
    set current view of container window to icon view
    set toolbar visible of container window to false
    set statusbar visible of container window to false
    set the bounds of container window to {$WINDOW_BOUNDS}
    set viewOptions to the icon view options of container window
    set arrangement of viewOptions to not arranged
    set icon size of viewOptions to $ICON_SIZE
    set background picture of viewOptions to file ".background:background.png"
    set position of item "$APP_NAME.app" of container window to {$APP_POSITION}
    set position of item "Applications" of container window to {$APPLICATIONS_POSITION}
    update without registering applications
    delay 2
    close
  end tell
end tell
APPLESCRIPT
}

detach_image() {
  local attempt
  for attempt in 1 2 3 4 5; do
    if hdiutil detach "$DEVICE" -quiet; then
      DEVICE=""
      return 0
    fi
    sleep 2
  done
  hdiutil detach "$DEVICE" -force -quiet
  DEVICE=""
}

convert_read_write_image() {
  mkdir -p "$(dirname "$OUTPUT")"
  rm -f "$OUTPUT"
  hdiutil convert "$READ_WRITE_DMG" -format UDZO -imagekey zlib-level=9 -ov -o "$OUTPUT" >/dev/null
}

build_with_layout() {
  hdiutil create -volname "$VOLUME_NAME" -srcfolder "$STAGING" -fs HFS+ -format UDRW -ov "$READ_WRITE_DMG" >/dev/null
  attach_read_write_image
  if ! apply_finder_layout; then
    log "Finder layout failed, continuing with an unstyled window"
  fi
  sync
  detach_image
  convert_read_write_image
}

require_command hdiutil
[[ -d "$APP_PATH" ]] || fail "app not found: $APP_PATH"
stage_contents
if [[ "$APPLY_LAYOUT" == true ]]; then
  build_with_layout
else
  create_compressed_image
fi
log "built $OUTPUT"
