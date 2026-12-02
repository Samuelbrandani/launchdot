#!/usr/bin/env bash
set -euo pipefail

source "$(dirname "${BASH_SOURCE[0]}")/assert.sh"

SCRIPTS="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

APP="$WORK/Launchdot.app"
mkdir -p "$APP/Contents/MacOS"
cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleExecutable</key><string>Launchdot</string>
  <key>CFBundleIdentifier</key><string>com.samuelbrandani.launchdot</string>
  <key>CFBundlePackageType</key><string>APPL</string>
</dict>
</plist>
PLIST
printf '#!/bin/sh\nexit 0\n' > "$APP/Contents/MacOS/Launchdot"
chmod +x "$APP/Contents/MacOS/Launchdot"

"$SCRIPTS/build-dmg.sh" "$APP" "$WORK/good.dmg" --no-layout
assert_file "$WORK/good.dmg" "dmg is produced"

"$SCRIPTS/verify-dmg.sh" "$WORK/good.dmg"
ASSERTIONS=$((ASSERTIONS + 1))

BAD_SOURCE="$WORK/bad-source"
mkdir -p "$BAD_SOURCE"
cp -R "$APP" "$BAD_SOURCE/Launchdot.app"
hdiutil create -volname Launchdot -srcfolder "$BAD_SOURCE" -format UDZO -ov "$WORK/bad.dmg" >/dev/null
assert_fails "verifier rejects a dmg without the Applications symlink" "$SCRIPTS/verify-dmg.sh" "$WORK/bad.dmg"

finish dmg_test
