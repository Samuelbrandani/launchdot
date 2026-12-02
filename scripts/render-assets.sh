#!/usr/bin/env bash
set -euo pipefail

source "$(dirname "${BASH_SOURCE[0]}")/lib/common.sh"

ROOT="$(repo_root)"
ICONSET_DIR="${1:-$ROOT/Sources/App/Assets.xcassets/AppIcon.appiconset}"
DMG_BACKGROUND="${2:-$ROOT/Design/dmg-background.png}"
README_HERO="${3:-$ROOT/docs/assets/readme-hero.png}"

readonly ICON_SIZES="16:icon_16x16.png 32:icon_16x16@2x.png 32:icon_32x32.png 64:icon_32x32@2x.png 128:icon_128x128.png 256:icon_128x128@2x.png 256:icon_256x256.png 512:icon_256x256@2x.png 512:icon_512x512.png 1024:icon_512x512@2x.png"
readonly SMALL_ICON_MAX_PIXELS=64

icon_source() {
  if (( $1 <= SMALL_ICON_MAX_PIXELS )); then
    echo "$ROOT/Design/AppIcon-small.svg"
  else
    echo "$ROOT/Design/AppIcon.svg"
  fi
}

render_icons() {
  local entry pixels name
  mkdir -p "$ICONSET_DIR"
  for entry in $ICON_SIZES; do
    pixels="${entry%%:*}"
    name="${entry#*:}"
    rsvg-convert --width "$pixels" --height "$pixels" "$(icon_source "$pixels")" --output "$ICONSET_DIR/$name"
  done
}

render_dmg_background() {
  mkdir -p "$(dirname "$DMG_BACKGROUND")"
  rsvg-convert --width 660 --height 400 "$ROOT/Design/dmg-background.svg" --output "$DMG_BACKGROUND"
}

render_readme_hero() {
  mkdir -p "$(dirname "$README_HERO")"
  rsvg-convert --width 1280 --height 400 "$ROOT/Design/readme-hero.svg" --output "$README_HERO"
}

require_command rsvg-convert
render_icons
render_dmg_background
render_readme_hero
log "rendered icons to $ICONSET_DIR, background to $DMG_BACKGROUND and hero to $README_HERO"
