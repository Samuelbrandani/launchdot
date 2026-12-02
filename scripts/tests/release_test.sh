#!/usr/bin/env bash
set -euo pipefail

source "$(dirname "${BASH_SOURCE[0]}")/assert.sh"

SCRIPTS="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

assert_fails "release rejects an unknown argument" "$SCRIPTS/release.sh" --bogus

MESSAGE="$("$SCRIPTS/release.sh" --bogus 2>&1 || true)"
assert_eq "error: unknown argument: --bogus" "$MESSAGE" "release names the unknown argument"

MESSAGE="$(env -u DEVELOPER_ID_IDENTITY -u APPLE_TEAM_ID "$SCRIPTS/release.sh" 2>&1 | tail -1 || true)"
assert_eq "error: missing environment variable: DEVELOPER_ID_IDENTITY" "$MESSAGE" "release requires the Developer ID identity"

MESSAGE="$(env -u APPLE_TEAM_ID DEVELOPER_ID_IDENTITY=x "$SCRIPTS/release.sh" 2>&1 | tail -1 || true)"
assert_eq "error: missing environment variable: APPLE_TEAM_ID" "$MESSAGE" "release requires the team id"

MESSAGE="$(env -u DEVELOPER_ID_IDENTITY -u APPLE_TEAM_ID PATH=/usr/bin:/bin "$SCRIPTS/release.sh" 2>&1 | tail -1 || true)"
assert_eq "error: missing environment variable: DEVELOPER_ID_IDENTITY" "$MESSAGE" "release checks the environment before the toolchain"

VERSION="$("$SCRIPTS/version.sh" | sed -n 's/^MARKETING_VERSION=//p')"
if [[ "$VERSION" == *-dev* ]]; then
  MESSAGE="$(DEVELOPER_ID_IDENTITY=x APPLE_TEAM_ID=y "$SCRIPTS/release.sh" 2>&1 | tail -1 || true)"
  assert_eq "error: refusing to release a non-tag build ($VERSION); check out a v* tag" "$MESSAGE" "release refuses a dev version"
fi

finish release_test
