#!/usr/bin/env bash
set -euo pipefail

source "$(dirname "${BASH_SOURCE[0]}")/assert.sh"

SCRIPTS="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

APPCAST="$WORK/appcast.xml"
cp "$SCRIPTS/tests/fixtures/appcast-input.xml" "$APPCAST"

xpath() {
  xmllint --xpath "$1" "$APPCAST"
}

swift "$SCRIPTS/AppcastFinalizer.swift" "$APPCAST"

assert_eq \
  "https://github.com/Samuelbrandani/launchdot/releases/download/v1.0.0/Launchdot-1.0.0.dmg" \
  "$(xpath 'string(//item[1]/enclosure/@url)')" \
  "stable item points at its release asset"
assert_eq \
  "https://github.com/Samuelbrandani/launchdot/releases/download/v1.1.0-beta.1/Launchdot-1.1.0-beta.1.dmg" \
  "$(xpath 'string(//item[2]/enclosure/@url)')" \
  "beta item points at its release asset"
assert_eq "0" "$(xpath 'count(//item[1]/*[local-name()="channel"])')" "stable item has no channel"
assert_eq "beta" "$(xpath 'string(//item[2]/*[local-name()="channel"])')" "beta item is on the beta channel"

swift "$SCRIPTS/AppcastFinalizer.swift" "$APPCAST"
assert_eq "1" "$(xpath 'count(//item[2]/*[local-name()="channel"])')" "finalizer is idempotent"

finish appcast_finalizer_test
