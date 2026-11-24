#!/bin/zsh
set -euo pipefail
# 「系统」页数据内核回归：纯逻辑断言 + 一次真机采样冒烟测。
# 全程只读本机内核计数：不联网、不写用户数据目录、不执行外部命令。
ROOT_DIR="${0:A:h:h}"
TEST_DIR=$(mktemp -d "${TMPDIR:-/tmp}/codex-energy-system-metrics.XXXXXX")
trap 'rm -rf "$TEST_DIR"' EXIT
cp "$ROOT_DIR/Tests/SystemMetricsTests.swift" "$TEST_DIR/main.swift"
SDK="${CODEX_PET_ENERGY_SDK:-$(xcrun --show-sdk-path)}"
SWIFT_ARGS=(-swift-version 5 -sdk "$SDK" -module-cache-path "$TEST_DIR/clang")
swiftc "${SWIFT_ARGS[@]}" \
    "$ROOT_DIR/Sources/CodexPetEnergy/SystemMetricsModels.swift" \
    "$ROOT_DIR/Sources/CodexPetEnergy/SystemMetricsSampler.swift" \
    "$ROOT_DIR/Sources/CodexPetEnergy/SystemMetricsSelfTest.swift" \
    "$TEST_DIR/main.swift" -o "$TEST_DIR/system-metrics-tests"
"$TEST_DIR/system-metrics-tests"
