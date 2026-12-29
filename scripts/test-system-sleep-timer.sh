#!/bin/zsh
set -euo pipefail
ROOT_DIR="${0:A:h:h}"
TEST_DIR=$(mktemp -d "${TMPDIR:-/tmp}/system-sleep-timer.XXXXXX")
trap 'rm -r -- "$TEST_DIR"' EXIT
swiftc -swift-version 5 -sdk "${CODEX_PET_ENERGY_SDK:-$(xcrun --show-sdk-path)}" \
  -module-cache-path "${CODEX_PET_ENERGY_MODULE_CACHE:-$TEST_DIR/clang}" \
  "$ROOT_DIR/Sources/CodexPetEnergy/SystemSleepTimer.swift" \
  "$ROOT_DIR/Tests/SystemSleepTimerTests.swift" -o "$TEST_DIR/system-sleep-timer-tests"
"$TEST_DIR/system-sleep-timer-tests"
