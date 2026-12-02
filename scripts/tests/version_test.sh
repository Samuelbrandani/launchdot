#!/usr/bin/env bash
set -euo pipefail

source "$(dirname "${BASH_SOURCE[0]}")/assert.sh"

VERSION_SCRIPT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/version.sh"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

commit() {
  git -c user.name=test -c user.email=test@example.com -c commit.gpgsign=false commit --allow-empty -q -m "$1"
}

read_key() {
  "$VERSION_SCRIPT" | sed -n "s/^$1=//p"
}

cd "$WORK"
git init -q
commit first

assert_eq "0.0.0-dev" "$(read_key MARKETING_VERSION)" "no tag yields dev version"
assert_eq "1" "$(read_key CURRENT_PROJECT_VERSION)" "build number counts commits"

git tag v1.2.0
assert_eq "1.2.0" "$(read_key MARKETING_VERSION)" "exact tag is the marketing version"
assert_eq "stable" "$(read_key CHANNEL)" "plain tag is stable"

commit second
assert_eq "1.2.0-dev.1" "$(read_key MARKETING_VERSION)" "commits after a tag are dev builds"

commit third
git tag v1.3.0-beta.1
assert_eq "1.3.0-beta.1" "$(read_key MARKETING_VERSION)" "beta tag is the marketing version"
assert_eq "beta" "$(read_key CHANNEL)" "prerelease tag is beta"
assert_eq "3" "$(read_key CURRENT_PROJECT_VERSION)" "build number follows commit count"

git tag -d v1.3.0-beta.1 >/dev/null
git tag v1.4
assert_fails "malformed release tag is rejected" "$VERSION_SCRIPT"

finish version_test
