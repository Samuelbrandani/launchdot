#!/usr/bin/env bash
set -euo pipefail

source "$(dirname "${BASH_SOURCE[0]}")/lib/common.sh"

[[ $# -eq 2 ]] || fail "usage: render-cask.sh <version> <sha256>"
VERSION="$1"
SHA256="$2"

[[ "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || fail "only stable versions go into the cask: $VERSION"
[[ "$SHA256" =~ ^[0-9a-f]{64}$ ]] || fail "sha256 must be 64 lowercase hex characters"

sed -e "s/@VERSION@/$VERSION/" -e "s/@SHA256@/$SHA256/" "$(repo_root)/Casks/launchdot.rb"
