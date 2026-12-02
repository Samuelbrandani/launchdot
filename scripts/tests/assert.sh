#!/usr/bin/env bash
set -euo pipefail

ASSERTIONS=0

assert_eq() {
  local expected="$1" actual="$2" label="$3"
  ASSERTIONS=$((ASSERTIONS + 1))
  if [[ "$expected" != "$actual" ]]; then
    printf 'FAIL %s\n  expected: %s\n  actual:   %s\n' "$label" "$expected" "$actual" >&2
    exit 1
  fi
}

assert_file() {
  local path="$1" label="$2"
  ASSERTIONS=$((ASSERTIONS + 1))
  if [[ ! -f "$path" ]]; then
    printf 'FAIL %s\n  missing file: %s\n' "$label" "$path" >&2
    exit 1
  fi
}

assert_fails() {
  local label="$1"
  shift
  ASSERTIONS=$((ASSERTIONS + 1))
  if "$@" >/dev/null 2>&1; then
    printf 'FAIL %s\n  command unexpectedly succeeded: %s\n' "$label" "$*" >&2
    exit 1
  fi
}

finish() {
  printf 'PASS %s (%d assertions)\n' "$1" "$ASSERTIONS"
}
