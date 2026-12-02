#!/bin/bash
set -euo pipefail

readonly TELEMETRY_ENV="LAUNCHDOT_TELEMETRY_FILE"
readonly SAMPLE_INTERVAL_SECONDS=10
readonly CALIBRATION_GAP_SECONDS=2
readonly SNAPSHOT_TIMEOUT_TICKS=50
readonly MINIMUM_SAMPLES=4

usage() {
  echo "usage: Tools/idle-soak.sh <Launchdot.app> [duration-seconds=600] [settle-seconds=30]" >&2
  exit 64
}

[[ $# -ge 1 ]] || usage

app="$1"
duration="${2:-600}"
settle="${3:-30}"
measure_seconds=$((duration - settle))

if (( measure_seconds < MINIMUM_SAMPLES * SAMPLE_INTERVAL_SECONDS )); then
  echo "duration must exceed settle by at least $((MINIMUM_SAMPLES * SAMPLE_INTERVAL_SECONDS)) seconds" >&2
  exit 64
fi

executable="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleExecutable' "$app/Contents/Info.plist")"
binary="$app/Contents/MacOS/$executable"
[[ -x "$binary" ]] || { echo "executable not found: $binary" >&2; exit 66; }

out_dir="${SOAK_OUTPUT_DIR:-build/idle-soak}"
mkdir -p "$out_dir"
telemetry="$out_dir/telemetry.json"
report="$out_dir/idle-soak-report.json"
rm -f "$telemetry" "$out_dir"/snapshot-*.json

env "$TELEMETRY_ENV=$telemetry" "$binary" >"$out_dir/app.log" 2>&1 &
pid=$!
trap 'kill "$pid" 2>/dev/null || true' EXIT

assert_alive() {
  kill -0 "$pid" 2>/dev/null || { echo "Launchdot exited during the soak; see $out_dir/app.log" >&2; exit 1; }
}

request_snapshot() {
  local destination="$1"
  local ticks=0
  rm -f "$telemetry"
  kill -USR1 "$pid"
  until [[ -s "$telemetry" ]]; do
    sleep 0.2
    assert_alive
    ticks=$((ticks + 1))
    if (( ticks >= SNAPSHOT_TIMEOUT_TICKS )); then
      echo "no telemetry from pid $pid; is TelemetryReporter installed at launch?" >&2
      exit 1
    fi
  done
  mv "$telemetry" "$destination"
}

declare -a samples=()

sample() {
  local elapsed="$1" resident cpu_ms
  resident="$(ps -o rss= -p "$pid" | tr -d ' ')"
  cpu_ms="$(ps -o cputime= -p "$pid" | awk '{n = split($1, parts, ":"); total = 0; for (i = 1; i <= n; i++) total = total * 60 + parts[i]; printf "%d", total * 1000}')"
  samples+=("{\"elapsedSeconds\":$elapsed,\"residentKilobytes\":$resident,\"cpuMilliseconds\":$cpu_ms}")
}

for ((second = 0; second < settle; second++)); do
  sleep 1
  assert_alive
done

request_snapshot "$out_dir/snapshot-after-settle.json"
sleep "$CALIBRATION_GAP_SECONDS"
request_snapshot "$out_dir/snapshot-after-calibration.json"

started_at=$SECONDS
sample 0
while (( SECONDS - started_at < measure_seconds )); do
  sleep "$SAMPLE_INTERVAL_SECONDS"
  assert_alive
  sample $((SECONDS - started_at))
done

request_snapshot "$out_dir/snapshot-after-idle.json"

joined="$(IFS=,; echo "${samples[*]}")"
cat > "$report" <<EOF
{
  "settleSeconds": $settle,
  "durationSeconds": $duration,
  "afterSettle": $(cat "$out_dir/snapshot-after-settle.json"),
  "afterCalibration": $(cat "$out_dir/snapshot-after-calibration.json"),
  "afterIdle": $(cat "$out_dir/snapshot-after-idle.json"),
  "samples": [$joined]
}
EOF

echo "report: $report"
