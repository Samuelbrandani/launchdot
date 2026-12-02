#!/usr/bin/env bash
set -euo pipefail

source "$(dirname "${BASH_SOURCE[0]}")/lib/common.sh"

[[ $# -eq 2 ]] || fail "usage: notarize.sh <submission-file> <staple-target>"
SUBMISSION="$1"
STAPLE_TARGET="$2"
NOTARY_PROFILE="${NOTARY_PROFILE:-$DEFAULT_NOTARY_PROFILE}"
RESULT_FILE="$(mktemp)"
trap 'rm -f "$RESULT_FILE"' EXIT

submit() {
  if [[ -n "${KEYCHAIN_PATH:-}" ]]; then
    xcrun notarytool submit "$SUBMISSION" \
      --keychain-profile "$NOTARY_PROFILE" --keychain "$KEYCHAIN_PATH" \
      --wait --timeout 30m --output-format plist > "$RESULT_FILE"
  else
    xcrun notarytool submit "$SUBMISSION" \
      --keychain-profile "$NOTARY_PROFILE" \
      --wait --timeout 30m --output-format plist > "$RESULT_FILE"
  fi
}

fetch_log() {
  if [[ -n "${KEYCHAIN_PATH:-}" ]]; then
    xcrun notarytool log "$1" --keychain-profile "$NOTARY_PROFILE" --keychain "$KEYCHAIN_PATH"
  else
    xcrun notarytool log "$1" --keychain-profile "$NOTARY_PROFILE"
  fi
}

result_field() {
  plutil -extract "$1" raw -o - "$RESULT_FILE" 2>/dev/null || true
}

require_command xcrun
log "submitting $SUBMISSION for notarization"
submit || log "notarytool exited with a non-zero status"

STATUS="$(result_field status)"
SUBMISSION_ID="$(result_field id)"

if [[ "$STATUS" != "Accepted" ]]; then
  if [[ -n "$SUBMISSION_ID" ]]; then
    fetch_log "$SUBMISSION_ID" >&2 || true
  fi
  fail "notarization finished with status '${STATUS:-unknown}'"
fi

log "stapling $STAPLE_TARGET"
xcrun stapler staple "$STAPLE_TARGET"
xcrun stapler validate "$STAPLE_TARGET"
