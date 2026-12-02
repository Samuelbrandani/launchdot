#!/bin/bash
set -euo pipefail

readonly DEFAULT_TIME_LIMIT="30s"
readonly KINDS=(time-profiler allocations hitches energy)

usage() {
  cat >&2 <<'USAGE'
usage: Tools/profile.sh <kind> <Launchdot.app> [time-limit=30s]
kinds: time-profiler | allocations | hitches | energy | all
output: build/profiles/<timestamp>/<kind>.trace (override the folder with PROFILE_OUTPUT_DIR)
USAGE
  exit 64
}

template_for() {
  case "$1" in
    time-profiler) echo "Time Profiler" ;;
    allocations) echo "Allocations" ;;
    hitches) echo "Animation Hitches" ;;
    energy) echo "Energy Log" ;;
    *) usage ;;
  esac
}

require_template() {
  local template="$1" templates
  templates="$(xcrun xctrace list templates)"
  if ! grep -Fxq "$template" <<<"$templates"; then
    echo "xctrace has no template named '$template'. Available templates:" >&2
    echo "$templates" >&2
    exit 1
  fi
}

record() {
  local kind="$1" app="$2" limit="$3" template output
  template="$(template_for "$kind")"
  require_template "$template"
  output="$out_dir/$kind.trace"
  rm -rf "$output"
  echo "recording '$template' for $limit -> $output"
  xcrun xctrace record \
    --template "$template" \
    --output "$output" \
    --time-limit "$limit" \
    --no-prompt \
    --launch -- "$app"
}

[[ $# -ge 2 ]] || usage

kind="$1"
app="$2"
limit="${3:-$DEFAULT_TIME_LIMIT}"
[[ -d "$app" ]] || { echo "app bundle not found: $app" >&2; exit 66; }

out_dir="${PROFILE_OUTPUT_DIR:-build/profiles/$(date +%Y%m%d-%H%M%S)}"
mkdir -p "$out_dir"

if [[ "$kind" == "all" ]]; then
  for each in "${KINDS[@]}"; do
    record "$each" "$app" "$limit"
  done
else
  record "$kind" "$app" "$limit"
fi

echo "traces in $out_dir"
