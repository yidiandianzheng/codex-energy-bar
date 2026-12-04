#!/bin/zsh
set -euo pipefail

# 1.5.20 / 109 的风险回归：竖条三段排序边界、隐藏集合与行数下限、
# 以及「推荐不得指向被隐藏账户」这条约束。
# 纯解析 + 纯函数：不联网、不读钥匙串、不启动 AppKit 运行时。

ROOT_DIR="${0:A:h:h}"
TEST_DIR=$(mktemp -d "${TMPDIR:-/tmp}/codex-energy-rail-visibility.XXXXXX")
trap 'rm -rf "$TEST_DIR"' EXIT

cp "$ROOT_DIR/Tests/RailVisibilityTests.swift" "$TEST_DIR/main.swift"

SWIFT_ARGS=(-swift-version 5)
if [[ -n "${CODEX_PET_ENERGY_SDK:-}" ]]; then
    SWIFT_ARGS+=(-sdk "$CODEX_PET_ENERGY_SDK")
fi

MODULE_CACHE="${CODEX_PET_ENERGY_MODULE_CACHE:-$TEST_DIR/clang}"
mkdir -p "$MODULE_CACHE"

swiftc "${SWIFT_ARGS[@]}" \
    -module-cache-path "$MODULE_CACHE" \
    "$ROOT_DIR/Sources/CodexPetEnergy/BalanceModels.swift" \
    "$ROOT_DIR/Sources/CodexPetEnergy/TokenFormatting.swift" \
    "$ROOT_DIR/Sources/CodexPetEnergy/QuotaLimitReading.swift" \
    "$ROOT_DIR/Sources/CodexPetEnergy/AccountVisibility.swift" \
    "$ROOT_DIR/Sources/CodexPetEnergy/UsageHistory.swift" \
    "$ROOT_DIR/Sources/CodexPetEnergy/QuotaForecast.swift" \
    "$ROOT_DIR/Sources/CodexPetEnergy/CreditAlert.swift" \
    "$ROOT_DIR/Sources/CodexPetEnergy/QuotaSemantics.swift" \
    "$ROOT_DIR/Sources/CodexPetEnergy/UsageInsightsModels.swift" \
    "$ROOT_DIR/Sources/CodexPetEnergy/UsageAdvisor.swift" \
    "$ROOT_DIR/Sources/CodexPetEnergy/EnergyPanelMode.swift" \
    "$ROOT_DIR/Sources/CodexPetEnergy/CompactPanelSize.swift" \
    "$ROOT_DIR/Sources/CodexPetEnergy/EnergyPanelLayout.swift" \
    "$TEST_DIR/main.swift" \
    -o "$TEST_DIR/rail-visibility-tests"

"$TEST_DIR/rail-visibility-tests"
