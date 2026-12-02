#!/usr/bin/env bash
set -euo pipefail

source "$(dirname "${BASH_SOURCE[0]}")/../lib/common.sh"

require_env CERTIFICATE_P12_BASE64
require_env CERTIFICATE_PASSWORD
require_env KEYCHAIN_PATH
require_env KEYCHAIN_PASSWORD

CERTIFICATE_FILE="$(mktemp)"
trap 'rm -f "$CERTIFICATE_FILE"' EXIT

security create-keychain -p "$KEYCHAIN_PASSWORD" "$KEYCHAIN_PATH"
security set-keychain-settings -lut 21600 "$KEYCHAIN_PATH"
security unlock-keychain -p "$KEYCHAIN_PASSWORD" "$KEYCHAIN_PATH"

printf '%s' "$CERTIFICATE_P12_BASE64" | base64 --decode > "$CERTIFICATE_FILE"
security import "$CERTIFICATE_FILE" -f pkcs12 -k "$KEYCHAIN_PATH" -P "$CERTIFICATE_PASSWORD" -T /usr/bin/codesign -T /usr/bin/security
security set-key-partition-list -S apple-tool:,apple:,codesign: -s -k "$KEYCHAIN_PASSWORD" "$KEYCHAIN_PATH" >/dev/null
security list-keychains -d user -s "$KEYCHAIN_PATH"
security find-identity -v -p codesigning "$KEYCHAIN_PATH"
