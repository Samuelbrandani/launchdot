#!/usr/bin/env bash
set -euo pipefail

source "$(dirname "${BASH_SOURCE[0]}")/../lib/common.sh"

require_env ASC_KEY_P8
require_env ASC_KEY_ID
require_env ASC_ISSUER_ID
require_env KEYCHAIN_PATH

NOTARY_PROFILE="${NOTARY_PROFILE:-$DEFAULT_NOTARY_PROFILE}"
KEY_FILE="$(mktemp)"
trap 'rm -f "$KEY_FILE"' EXIT

printf '%s' "$ASC_KEY_P8" > "$KEY_FILE"
xcrun notarytool store-credentials "$NOTARY_PROFILE" \
  --key "$KEY_FILE" \
  --key-id "$ASC_KEY_ID" \
  --issuer "$ASC_ISSUER_ID" \
  --keychain "$KEYCHAIN_PATH"
