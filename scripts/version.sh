#!/usr/bin/env bash
set -euo pipefail

source "$(dirname "${BASH_SOURCE[0]}")/lib/common.sh"

readonly RELEASE_TAG_PATTERN='^v[0-9]+\.[0-9]+\.[0-9]+(-(beta|rc)\.[0-9]+)?$'
readonly DEV_VERSION="0.0.0-dev"

exact_tag() {
  git describe --tags --exact-match --match 'v*' 2>/dev/null || true
}

nearest_tag() {
  git describe --tags --abbrev=0 --match 'v*' 2>/dev/null || true
}

marketing_version() {
  local tag nearest distance
  tag="$(exact_tag)"
  if [[ -n "$tag" ]]; then
    if [[ ! "$tag" =~ $RELEASE_TAG_PATTERN ]]; then
      fail "invalid release tag: $tag"
    fi
    printf '%s\n' "${tag#v}"
    return
  fi
  nearest="$(nearest_tag)"
  if [[ -z "$nearest" ]]; then
    printf '%s\n' "$DEV_VERSION"
    return
  fi
  distance="$(git rev-list --count "${nearest}..HEAD")"
  printf '%s-dev.%s\n' "${nearest#v}" "$distance"
}

channel_for() {
  if [[ "$1" == *-* ]]; then
    printf '%s\n' "$BETA_CHANNEL_NAME"
  else
    printf '%s\n' "$STABLE_CHANNEL_NAME"
  fi
}

main() {
  local marketing
  marketing="$(marketing_version)"
  printf 'MARKETING_VERSION=%s\n' "$marketing"
  printf 'CURRENT_PROJECT_VERSION=%s\n' "$(git rev-list --count HEAD)"
  printf 'CHANNEL=%s\n' "$(channel_for "$marketing")"
}

main
