#!/bin/zsh
set -euo pipefail
# Offline fixtures only: does not invoke keychain, network, or local credentials.
ROOT_DIR="${0:A:h:h}"
TEST_DIR=$(mktemp -d "${TMPDIR:-/tmp}/codex-energy-grok-bot.XXXXXX")
trap 'rm -rf "$TEST_DIR"' EXIT
cp "$ROOT_DIR/Tests/GrokBotParsingTests.swift" "$TEST_DIR/main.swift"
SWIFT_ARGS=(-swift-version 5)
if [[ -n "${CODEX_PET_ENERGY_SDK:-}" ]]; then
    SWIFT_ARGS+=(-sdk "$CODEX_PET_ENERGY_SDK")
fi
MODULE_CACHE="${CODEX_PET_ENERGY_MODULE_CACHE:-$TEST_DIR/clang}"
mkdir -p "$MODULE_CACHE"
swiftc "${SWIFT_ARGS[@]}" -module-cache-path "$MODULE_CACHE" \
    "$ROOT_DIR/Sources/CodexPetEnergy/BalanceModels.swift" \
    "$ROOT_DIR/Sources/CodexPetEnergy/QuotaLimitReading.swift" \
    "$ROOT_DIR/Sources/CodexPetEnergy/CursorBalanceClient.swift" \
    "$ROOT_DIR/Sources/CodexPetEnergy/GrokBotBalanceClient.swift" \
    "$TEST_DIR/main.swift" -lsqlite3 -o "$TEST_DIR/grok-bot-tests"
"$TEST_DIR/grok-bot-tests"
