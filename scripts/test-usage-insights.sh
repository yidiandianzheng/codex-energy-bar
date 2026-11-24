#!/bin/zsh
set -euo pipefail
# 纯 Foundation 数据内核回归：不读真实日志、不写用户配置目录（只用临时目录）。
ROOT_DIR="${0:A:h:h}"
TEST_DIR=$(mktemp -d "${TMPDIR:-/tmp}/codex-energy-usage-insights.XXXXXX")
trap 'rm -rf "$TEST_DIR"' EXIT
cp "$ROOT_DIR/Tests/UsageInsightsTests.swift" "$TEST_DIR/main.swift"
SWIFT_ARGS=(-swift-version 5)
if [[ -n "${CODEX_PET_ENERGY_SDK:-}" ]]; then
    SWIFT_ARGS+=(-sdk "$CODEX_PET_ENERGY_SDK")
fi
swiftc "${SWIFT_ARGS[@]}" \
    -module-cache-path "$TEST_DIR/clang" \
    "$ROOT_DIR/Sources/CodexPetEnergy/UsageHistory.swift" \
    "$ROOT_DIR/Sources/CodexPetEnergy/QuotaForecast.swift" \
    "$ROOT_DIR/Sources/CodexPetEnergy/UsageInsightsSelfTest.swift" \
    "$TEST_DIR/main.swift" -o "$TEST_DIR/usage-insights-tests"
"$TEST_DIR/usage-insights-tests"
