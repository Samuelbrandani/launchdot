#!/usr/bin/env bash
set -euo pipefail

source "$(dirname "${BASH_SOURCE[0]}")/assert.sh"

SCRIPTS="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

assert_fails "notarize requires two arguments" "$SCRIPTS/notarize.sh"
assert_fails "notarize rejects a single argument" "$SCRIPTS/notarize.sh" only-one
assert_fails "certificate import requires its secrets" \
  env -u CERTIFICATE_P12_BASE64 -u CERTIFICATE_PASSWORD -u KEYCHAIN_PATH -u KEYCHAIN_PASSWORD \
  "$SCRIPTS/ci/import-certificate.sh"
assert_fails "notary profile requires its secrets" \
  env -u ASC_KEY_P8 -u ASC_KEY_ID -u ASC_ISSUER_ID -u KEYCHAIN_PATH \
  "$SCRIPTS/ci/store-notary-profile.sh"

MESSAGE="$(env -u ASC_KEY_P8 "$SCRIPTS/ci/store-notary-profile.sh" 2>&1 || true)"
assert_eq "error: missing environment variable: ASC_KEY_P8" "$MESSAGE" "notary profile names the missing secret"

MESSAGE="$(env -u CERTIFICATE_P12_BASE64 "$SCRIPTS/ci/import-certificate.sh" 2>&1 || true)"
assert_eq "error: missing environment variable: CERTIFICATE_P12_BASE64" "$MESSAGE" "certificate import names the missing secret"

finish notarize_test
