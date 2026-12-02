#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")"

for test_script in ./*_test.sh; do
  bash "$test_script"
done
