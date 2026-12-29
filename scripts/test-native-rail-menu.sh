#!/bin/zsh
# 桌面交互回归，短暂显示无可用操作的测试菜单。不会移动系统鼠标或发出系统点击。
set -euo pipefail
cd "${0:A:h:h}"
TEST_DIR=$(mktemp -d "${TMPDIR:-/tmp}/compute-ring-native-menu.XXXXXX")
trap 'rm -rf "$TEST_DIR"' EXIT
SOURCES=(Sources/CodexPetEnergy/*.swift)
SOURCES=(${SOURCES:#Sources/CodexPetEnergy/main.swift})
swiftc -parse-as-library -swift-version 5 -sdk "${CODEX_PET_ENERGY_SDK:-$(xcrun --show-sdk-path)}" \
  -module-cache-path "${CODEX_PET_ENERGY_MODULE_CACHE:-$TEST_DIR/cache}" \
  "${SOURCES[@]}" Tests/NativeRailMenuTests.swift -o "$TEST_DIR/native-menu"
"$TEST_DIR/native-menu"
