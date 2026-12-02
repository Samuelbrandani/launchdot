#!/usr/bin/env bash
set -euo pipefail

source "$(dirname "${BASH_SOURCE[0]}")/lib/common.sh"

[[ $# -eq 1 ]] || fail "usage: generate-appcast.sh <archives-dir>"
ARCHIVES_DIR="$1"
[[ -d "$ARCHIVES_DIR" ]] || fail "archives directory not found: $ARCHIVES_DIR"
require_env SPARKLE_ED_PRIVATE_KEY

ROOT="$(repo_root)"
KEY_FILE="$(mktemp)"
trap 'rm -f "$KEY_FILE"' EXIT

locate_sparkle_bin() {
  local candidate
  for candidate in "${SPARKLE_BIN:-}" "$ROOT/build/SourcePackages/artifacts/sparkle/Sparkle/bin"; do
    if [[ -n "$candidate" && -x "$candidate/generate_appcast" ]]; then
      printf '%s\n' "$candidate"
      return
    fi
  done
  fail "generate_appcast not found; build once with release.sh or set SPARKLE_BIN"
}

SPARKLE_TOOLS="$(locate_sparkle_bin)"
printf '%s' "$SPARKLE_ED_PRIVATE_KEY" > "$KEY_FILE"

log "generating appcast from $ARCHIVES_DIR"
"$SPARKLE_TOOLS/generate_appcast" \
  --ed-key-file "$KEY_FILE" \
  --maximum-deltas 0 \
  --embed-release-notes \
  "$ARCHIVES_DIR"

swift "$ROOT/scripts/AppcastFinalizer.swift" "$ARCHIVES_DIR/appcast.xml"

UNSIGNED="$(xmllint --xpath 'count(//item/enclosure[not(@*[local-name()="edSignature"])])' "$ARCHIVES_DIR/appcast.xml")"
[[ "$UNSIGNED" == "0" ]] || fail "$UNSIGNED appcast item(s) lack sparkle:edSignature; SUPublicEDKey in the app must match SPARKLE_ED_PRIVATE_KEY"
log "appcast ready: $ARCHIVES_DIR/appcast.xml"
