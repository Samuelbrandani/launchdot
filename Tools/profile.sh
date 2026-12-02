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

is_kind() {
  local candidate="$1" each
  for each in "${KINDS[@]}" all; do
    [[ "$candidate" == "$each" ]] && return 0
  done
  return 1
}

template_candidates() {
  case "$1" in
    time-profiler) echo "Time Profiler" ;;
    allocations) echo "Allocations" ;;
    hitches) echo "Animation Hitches" ;;
    energy) printf '%s\n' "Power Profiler" "Energy Log" ;;
    *) usage ;;
  esac
}

resolve_template() {
  local kind="$1" candidate
  while IFS= read -r candidate; do
    if grep -Fxq "$candidate" <<<"$available_templates"; then
      echo "$candidate"
      return 0
    fi
  done < <(template_candidates "$kind")
  echo "xctrace has no template for '$kind' (tried: $(template_candidates "$kind" | paste -sd, -)). Available templates:" >&2
  echo "$available_templates" >&2
  exit 1
}

record() {
  local kind="$1" template="$2" app="$3" limit="$4" output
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
is_kind "$kind" || usage
[[ -d "$app" ]] || { echo "app bundle not found: $app" >&2; exit 66; }

if [[ "$kind" == "all" ]]; then
  selected=("${KINDS[@]}")
else
  selected=("$kind")
fi

available_templates="$(xcrun xctrace list templates)"
templates=()
for each in "${selected[@]}"; do
  templates+=("$(resolve_template "$each")")
done

out_dir="${PROFILE_OUTPUT_DIR:-build/profiles/$(date +%Y%m%d-%H%M%S)}"
mkdir -p "$out_dir"

for index in "${!selected[@]}"; do
  record "${selected[$index]}" "${templates[$index]}" "$app" "$limit"
done

echo "traces in $out_dir"
