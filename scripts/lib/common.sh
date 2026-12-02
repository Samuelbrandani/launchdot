#!/usr/bin/env bash
set -euo pipefail

readonly APP_NAME="Launchdot"
readonly SCHEME="Launchdot"
readonly PROJECT="Launchdot.xcodeproj"
readonly BUNDLE_ID="com.samuelbrandani.launchdot"
readonly REPO_SLUG="Samuelbrandani/launchdot"
readonly BETA_CHANNEL_NAME="beta"
readonly STABLE_CHANNEL_NAME="stable"
readonly DEFAULT_NOTARY_PROFILE="launchdot-notary"

repo_root() {
  (cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)
}

log() {
  printf '==> %s\n' "$*" >&2
}

fail() {
  printf 'error: %s\n' "$*" >&2
  exit 1
}

require_command() {
  command -v "$1" >/dev/null 2>&1 || fail "missing command: $1"
}

require_env() {
  [[ -n "${!1:-}" ]] || fail "missing environment variable: $1"
}

version_field() {
  "$(repo_root)/scripts/version.sh" | sed -n "s/^$1=//p"
}
