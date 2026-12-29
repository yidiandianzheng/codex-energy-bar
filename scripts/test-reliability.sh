#!/bin/zsh
set -euo pipefail
ROOT_DIR="${0:A:h:h}"
TEST_DIR=$(mktemp -d "${TMPDIR:-/tmp}/compute-ring-reliability.XXXXXX")
trap 'rm -rf "$TEST_DIR"' EXIT
cp "$ROOT_DIR/Tests/ReliabilityTests.swift" "$TEST_DIR/main.swift"
SWIFT_ARGS=(-swift-version 5 -sdk "${CODEX_PET_ENERGY_SDK:-$(xcrun --show-sdk-path)}")
MODULE_CACHE="${CODEX_PET_ENERGY_MODULE_CACHE:-$TEST_DIR/clang}"
mkdir -p "$MODULE_CACHE"
swiftc "${SWIFT_ARGS[@]}" -module-cache-path "$MODULE_CACHE" \
  "$ROOT_DIR/Sources/CodexPetEnergy/BalanceModels.swift" \
  "$ROOT_DIR/Sources/CodexPetEnergy/TokenFormatting.swift" \
  "$ROOT_DIR/Sources/CodexPetEnergy/QuotaLimitReading.swift" \
  "$ROOT_DIR/Sources/CodexPetEnergy/AccountVisibility.swift" \
  "$ROOT_DIR/Sources/CodexPetEnergy/BalanceConfig.swift" \
  "$ROOT_DIR/Sources/CodexPetEnergy/BalanceMonitor.swift" \
  "$ROOT_DIR/Sources/CodexPetEnergy/DeepSeekBalanceClient.swift" \
  "$ROOT_DIR/Sources/CodexPetEnergy/OpenAIBalanceClient.swift" \
  "$ROOT_DIR/Sources/CodexPetEnergy/AntigravityQuotaClient.swift" \
  "$ROOT_DIR/Sources/CodexPetEnergy/GeminiBalanceClient.swift" \
  "$ROOT_DIR/Sources/CodexPetEnergy/DoubaoBalanceClient.swift" \
  "$ROOT_DIR/Sources/CodexPetEnergy/DuMateBalanceClient.swift" \
  "$ROOT_DIR/Sources/CodexPetEnergy/WorkBuddyBalanceClient.swift" \
  "$ROOT_DIR/Sources/CodexPetEnergy/QwenWorkBalanceClient.swift" \
  "$ROOT_DIR/Sources/CodexPetEnergy/QoderBalanceClient.swift" \
  "$ROOT_DIR/Sources/CodexPetEnergy/TraeBalanceClient.swift" \
  "$ROOT_DIR/Sources/CodexPetEnergy/ZCodeBalanceClient.swift" \
  "$ROOT_DIR/Sources/CodexPetEnergy/CursorBalanceClient.swift" \
  "$ROOT_DIR/Sources/CodexPetEnergy/GrokBotBalanceClient.swift" \
  "$ROOT_DIR/Sources/CodexPetEnergy/ResetRadarSources.swift" \
  "$ROOT_DIR/Sources/CodexPetEnergy/ResetReferenceForecast.swift" \
  "$ROOT_DIR/Sources/CodexPetEnergy/AntigravityResetForecast.swift" \
  "$ROOT_DIR/Sources/CodexPetEnergy/ResetRadarSnapshot.swift" \
  "$ROOT_DIR/Sources/CodexPetEnergy/ResetRadarClient.swift" \
  "$ROOT_DIR/Sources/CodexPetEnergy/ResetRadarSelfTest.swift" \
  "$ROOT_DIR/Sources/CodexPetEnergy/CompactPointerTracking.swift" \
  "$ROOT_DIR/Sources/CodexPetEnergy/CompactActionTarget.swift" \
  "$ROOT_DIR/Sources/CodexPetEnergy/EnergyPanelMode.swift" \
  "$TEST_DIR/main.swift" -lsqlite3 -o "$TEST_DIR/reliability-tests"
"$TEST_DIR/reliability-tests"
