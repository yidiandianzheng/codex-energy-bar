#!/bin/zsh
set -euo pipefail
ROOT_DIR="${0:A:h:h}"
TEST_DIR=$(mktemp -d "${TMPDIR:-/tmp}/compute-ring-quota-semantics.XXXXXX")
trap 'rm -rf "$TEST_DIR"' EXIT
cp "$ROOT_DIR/Tests/QuotaSemanticsTests.swift" "$TEST_DIR/main.swift"
SWIFT_ARGS=(-swift-version 5 -sdk "${CODEX_PET_ENERGY_SDK:-$(xcrun --show-sdk-path)}")
MODULE_CACHE="${CODEX_PET_ENERGY_MODULE_CACHE:-$TEST_DIR/clang}"
mkdir -p "$MODULE_CACHE"
swiftc "${SWIFT_ARGS[@]}" -module-cache-path "$MODULE_CACHE" \
  "$ROOT_DIR/Sources/CodexPetEnergy/BalanceModels.swift" \
  "$ROOT_DIR/Sources/CodexPetEnergy/TokenFormatting.swift" \
  "$ROOT_DIR/Sources/CodexPetEnergy/QuotaLimitReading.swift" \
  "$ROOT_DIR/Sources/CodexPetEnergy/AccountVisibility.swift" \
  "$ROOT_DIR/Sources/CodexPetEnergy/QuotaForecast.swift" \
  "$ROOT_DIR/Sources/CodexPetEnergy/CreditAlert.swift" \
  "$ROOT_DIR/Sources/CodexPetEnergy/QuotaSemantics.swift" \
  "$ROOT_DIR/Sources/CodexPetEnergy/RateLimitResetCreditsSummary.swift" \
  "$TEST_DIR/main.swift" -o "$TEST_DIR/quota-semantics-tests"
"$TEST_DIR/quota-semantics-tests"
