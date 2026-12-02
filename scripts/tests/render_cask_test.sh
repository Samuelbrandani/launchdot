#!/usr/bin/env bash
set -euo pipefail

source "$(dirname "${BASH_SOURCE[0]}")/assert.sh"

SCRIPTS="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

SHA="0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef"
"$SCRIPTS/render-cask.sh" 1.2.3 "$SHA" > "$WORK/launchdot.rb"

assert_eq 'version "1.2.3"' "$(grep -E '^  version ' "$WORK/launchdot.rb" | sed 's/^  //')" "version is substituted"
assert_eq "sha256 \"$SHA\"" "$(grep -E '^  sha256 ' "$WORK/launchdot.rb" | sed 's/^  //')" "sha256 is substituted"
assert_eq "0" "$(grep -c '@' "$WORK/launchdot.rb" || true)" "no template tokens remain"
assert_eq "Syntax OK" "$(ruby -c "$WORK/launchdot.rb")" "rendered cask is valid Ruby"
assert_eq "1" "$(grep -c 'depends_on macos: ">= :sonoma"' "$WORK/launchdot.rb")" "macOS requirement is present"
assert_fails "malformed sha256 is rejected" "$SCRIPTS/render-cask.sh" 1.2.3 not-a-sha
assert_fails "beta versions are rejected" "$SCRIPTS/render-cask.sh" 1.2.3-beta.1 "$SHA"

finish render_cask_test
