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

FAKE_BIN="$(mktemp -d)"
trap 'rm -rf "$FAKE_BIN"' EXIT
cat > "$FAKE_BIN/security" <<'FAKE'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "$SECURITY_CALLS"
FAKE
chmod +x "$FAKE_BIN/security"
export SECURITY_CALLS="$FAKE_BIN/calls.log"
PATH="$FAKE_BIN:$PATH" \
  CERTIFICATE_P12_BASE64="$(printf 'p12' | base64)" \
  CERTIFICATE_PASSWORD=secret \
  KEYCHAIN_PATH="$FAKE_BIN/test.keychain-db" \
  KEYCHAIN_PASSWORD=keychain \
  "$SCRIPTS/ci/import-certificate.sh"
IMPORT_CALL="$(grep '^import ' "$SECURITY_CALLS")"
assert_eq "-f pkcs12" "$(grep -o -- '-f pkcs12' <<<"$IMPORT_CALL")" "certificate import names the pkcs12 format for its extensionless temp file"

finish notarize_test
