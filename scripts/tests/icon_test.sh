#!/usr/bin/env bash
set -euo pipefail

source "$(dirname "${BASH_SOURCE[0]}")/assert.sh"

SCRIPTS="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
ROOT="$(cd "$SCRIPTS/.." && pwd)"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

xmllint --noout "$ROOT/Design/AppIcon.svg" "$ROOT/Design/AppIcon-small.svg" "$ROOT/Design/dmg-background.svg" "$ROOT/Design/readme-hero.svg" "$ROOT/Design/readme-palette.svg"
ASSERTIONS=$((ASSERTIONS + 1))

"$SCRIPTS/render-assets.sh" "$WORK/appiconset" "$WORK/dmg-background.png" "$WORK/readme-hero.png"

width_of() {
  sips -g pixelWidth "$1" | awk '/pixelWidth/ {print $2}'
}

assert_eq "16" "$(width_of "$WORK/appiconset/icon_16x16.png")" "16 px"
assert_eq "32" "$(width_of "$WORK/appiconset/icon_16x16@2x.png")" "16@2x"
assert_eq "32" "$(width_of "$WORK/appiconset/icon_32x32.png")" "32 px"
assert_eq "64" "$(width_of "$WORK/appiconset/icon_32x32@2x.png")" "32@2x"
assert_eq "128" "$(width_of "$WORK/appiconset/icon_128x128.png")" "128 px"
assert_eq "256" "$(width_of "$WORK/appiconset/icon_128x128@2x.png")" "128@2x"
assert_eq "256" "$(width_of "$WORK/appiconset/icon_256x256.png")" "256 px"
assert_eq "512" "$(width_of "$WORK/appiconset/icon_256x256@2x.png")" "256@2x"
assert_eq "512" "$(width_of "$WORK/appiconset/icon_512x512.png")" "512 px"
assert_eq "1024" "$(width_of "$WORK/appiconset/icon_512x512@2x.png")" "512@2x"
assert_eq "660" "$(width_of "$WORK/dmg-background.png")" "dmg background width"

rsvg-convert --width 16 --height 16 "$ROOT/Design/AppIcon-small.svg" --output "$WORK/small-16.png"
rsvg-convert --width 64 --height 64 "$ROOT/Design/AppIcon-small.svg" --output "$WORK/small-64.png"
rsvg-convert --width 128 --height 128 "$ROOT/Design/AppIcon.svg" --output "$WORK/full-128.png"
assert_eq "$(shasum -a 256 < "$WORK/small-16.png")" "$(shasum -a 256 < "$WORK/appiconset/icon_16x16.png")" "16 px uses the small tile"
assert_eq "$(shasum -a 256 < "$WORK/small-64.png")" "$(shasum -a 256 < "$WORK/appiconset/icon_32x32@2x.png")" "64 px uses the small tile"
assert_eq "$(shasum -a 256 < "$WORK/full-128.png")" "$(shasum -a 256 < "$WORK/appiconset/icon_128x128.png")" "128 px uses the full icon"
assert_eq "1280" "$(width_of "$WORK/readme-hero.png")" "readme hero width"

finish icon_test
