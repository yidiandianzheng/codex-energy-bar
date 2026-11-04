#!/bin/zsh
set -euo pipefail
ROOT_DIR="${0:A:h:h}"
TEST_DIR=$(mktemp -d "${TMPDIR:-/tmp}/display-sleep-command.XXXXXX")
trap 'rm -r -- "$TEST_DIR"' EXIT
cp "$ROOT_DIR/Tests/DisplaySleepCommandTests.swift" "$TEST_DIR/main.swift"
SWIFT_ARGS=(-swift-version 5 -sdk "${CODEX_PET_ENERGY_SDK:-$(xcrun --show-sdk-path)}")
MODULE_CACHE="${CODEX_PET_ENERGY_MODULE_CACHE:-$TEST_DIR/clang}"
mkdir -p "$MODULE_CACHE"
swiftc "${SWIFT_ARGS[@]}" -module-cache-path "$MODULE_CACHE" \
  "$ROOT_DIR/Sources/CodexPetEnergy/DisplaySleepCommand.swift" \
  "$TEST_DIR/main.swift" -o "$TEST_DIR/display-sleep-command-tests"
"$TEST_DIR/display-sleep-command-tests"
