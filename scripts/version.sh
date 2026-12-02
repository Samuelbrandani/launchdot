#!/usr/bin/env bash
set -euo pipefail

source "$(dirname "${BASH_SOURCE[0]}")/lib/common.sh"

readonly RELEASE_TAG_PATTERN='^v[0-9]+\.[0-9]+\.[0-9]+(-(beta|rc)\.[0-9]+)?$'
readonly DEV_VERSION="0.0.0-dev"
readonly BUILD_RANK_SLOTS=100
readonly DEV_BUILD_RANK=0
readonly RC_RANK_OFFSET=50
readonly STABLE_BUILD_RANK=99

tags_at_head() {
  git tag --points-at HEAD --list 'v*'
}

exact_tag() {
  local ref="${GITHUB_REF_NAME:-}" tags count
  tags="$(tags_at_head)"
  if [[ -n "$ref" && "$ref" =~ $RELEASE_TAG_PATTERN ]] && printf '%s\n' "$tags" | grep -qxF "$ref"; then
    printf '%s\n' "$ref"
    return
  fi
  count="$(printf '%s' "$tags" | grep -c . || true)"
  if [[ "$count" -gt 1 ]]; then
    fail "more than one release tag points at HEAD ($(printf '%s' "$tags" | tr '\n' ' ')); set GITHUB_REF_NAME to the tag to build"
  fi
  printf '%s\n' "$tags"
}

nearest_tag() {
  git describe --tags --abbrev=0 --match 'v*' 2>/dev/null || true
}

marketing_version() {
  local tag nearest distance
  tag="$(exact_tag)" || exit 1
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

prerelease_number() {
  local number=$((10#${1##*.}))
  [[ "$number" -ge 1 && "$number" -le "$2" ]] || fail "prerelease number of $1 must be between 1 and $2"
  printf '%s\n' "$number"
}

build_rank() {
  local number
  case "$1" in
    *-dev*)
      printf '%s\n' "$DEV_BUILD_RANK"
      ;;
    *-beta.*)
      prerelease_number "$1" $((RC_RANK_OFFSET - 1))
      ;;
    *-rc.*)
      number="$(prerelease_number "$1" $((STABLE_BUILD_RANK - RC_RANK_OFFSET - 1)))" || exit 1
      printf '%s\n' $((RC_RANK_OFFSET + number))
      ;;
    *)
      printf '%s\n' "$STABLE_BUILD_RANK"
      ;;
  esac
}

build_number() {
  local commits rank
  commits="$(git rev-list --count HEAD)" || exit 1
  rank="$(build_rank "$1")" || exit 1
  printf '%s\n' $((commits * BUILD_RANK_SLOTS + rank))
}

channel_for() {
  if [[ "$1" == *-* ]]; then
    printf '%s\n' "$BETA_CHANNEL_NAME"
  else
    printf '%s\n' "$STABLE_CHANNEL_NAME"
  fi
}

main() {
  local marketing build
  marketing="$(marketing_version)"
  build="$(build_number "$marketing")"
  printf 'MARKETING_VERSION=%s\n' "$marketing"
  printf 'CURRENT_PROJECT_VERSION=%s\n' "$build"
  printf 'CHANNEL=%s\n' "$(channel_for "$marketing")"
}

main
