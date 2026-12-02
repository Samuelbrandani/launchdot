#!/usr/bin/env bash
set -euo pipefail

source "$(dirname "${BASH_SOURCE[0]}")/assert.sh"

VERSION_SCRIPT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/version.sh"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
unset GITHUB_REF_NAME

commit() {
  git -c user.name=test -c user.email=test@example.com -c commit.gpgsign=false commit --allow-empty -q -m "$1"
}

read_key() {
  "$VERSION_SCRIPT" | sed -n "s/^$1=//p"
}

read_key_for_ref() {
  GITHUB_REF_NAME="$1" "$VERSION_SCRIPT" | sed -n "s/^$2=//p"
}

cd "$WORK"
git init -q
commit first

assert_eq "0.0.0-dev" "$(read_key MARKETING_VERSION)" "no tag yields dev version"
assert_eq "100" "$(read_key CURRENT_PROJECT_VERSION)" "dev build number is the commit count times 100"

git tag v1.2.0
assert_eq "1.2.0" "$(read_key MARKETING_VERSION)" "exact tag is the marketing version"
assert_eq "stable" "$(read_key CHANNEL)" "plain tag is stable"
assert_eq "199" "$(read_key CURRENT_PROJECT_VERSION)" "stable build number ends in 99"

commit second
assert_eq "1.2.0-dev.1" "$(read_key MARKETING_VERSION)" "commits after a tag are dev builds"

commit third
git tag v1.3.0-beta.1
assert_eq "1.3.0-beta.1" "$(read_key MARKETING_VERSION)" "beta tag is the marketing version"
assert_eq "beta" "$(read_key CHANNEL)" "prerelease tag is beta"
assert_eq "301" "$(read_key CURRENT_PROJECT_VERSION)" "beta build number adds the beta number"
assert_eq "1.3.0-beta.1" "$(read_key_for_ref main MARKETING_VERSION)" "a branch ref name falls back to the tag at HEAD"
assert_eq "1.3.0-beta.1" "$(read_key_for_ref v9.9.9 MARKETING_VERSION)" "a ref name that is not at HEAD is ignored"

git tag v1.3.0-rc.2
assert_fails "two release tags at HEAD without a ref name are rejected" "$VERSION_SCRIPT"
assert_eq "1.3.0-beta.1" "$(read_key_for_ref v1.3.0-beta.1 MARKETING_VERSION)" "the ref name picks the beta tag"
assert_eq "301" "$(read_key_for_ref v1.3.0-beta.1 CURRENT_PROJECT_VERSION)" "beta on a shared commit keeps its rank"
assert_eq "1.3.0-rc.2" "$(read_key_for_ref v1.3.0-rc.2 MARKETING_VERSION)" "the ref name picks the rc tag"
assert_eq "352" "$(read_key_for_ref v1.3.0-rc.2 CURRENT_PROJECT_VERSION)" "rc build number is 50 plus the rc number"

git tag v1.3.0
assert_eq "1.3.0" "$(read_key_for_ref v1.3.0 MARKETING_VERSION)" "the ref name picks the stable tag"
assert_eq "stable" "$(read_key_for_ref v1.3.0 CHANNEL)" "stable tag on a shared commit is stable"
assert_eq "399" "$(read_key_for_ref v1.3.0 CURRENT_PROJECT_VERSION)" "stable outranks beta and rc on the same commit"
assert_eq "1.3.0-beta.1" "$(read_key_for_ref v1.3.0-beta.1 MARKETING_VERSION)" "a beta rerun after the stable tag stays beta"

git tag -d v1.3.0-beta.1 v1.3.0-rc.2 v1.3.0 >/dev/null
git tag v1.3.0-beta.50
assert_fails "beta number above 49 is rejected" "$VERSION_SCRIPT"

git tag -d v1.3.0-beta.50 >/dev/null
git tag v1.3.0-beta.08
assert_eq "308" "$(read_key CURRENT_PROJECT_VERSION)" "a zero-padded beta number is read as decimal"

git tag -d v1.3.0-beta.08 >/dev/null
git tag v1.4
assert_fails "malformed release tag is rejected" "$VERSION_SCRIPT"

finish version_test
