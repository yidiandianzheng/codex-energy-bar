#!/bin/zsh
# 自动隐藏偏好的同步机制契约：外部改写 → 通知 → 内存追上；自己写盘不被自己的通知绕回来；
# tick() 兜底轮询；deinit 摘观察者。
#
# 需要真实的 EnergyStore（Combine + AppKit），所以整套源码一起编译，
# 与 scripts/test-rail-video.sh 同一套参数，只是入口换成 Tests/AutoHideObserverTests.swift。
# 不写用户真实偏好：全部走临时 UserDefaults suite。
set -euo pipefail
ROOT_DIR="${0:A:h:h}"
cd "$ROOT_DIR"
SDK="${CODEX_PET_ENERGY_SDK:-$(xcrun --show-sdk-path)}"
TEST_BINARY=$(mktemp -t codex-autohide-observer)
MODULE_CACHE=$(mktemp -d -t codex-autohide-observer-clang)
trap 'rm -f "$TEST_BINARY"; rm -rf "$MODULE_CACHE"' EXIT
SOURCES=(Sources/CodexPetEnergy/*.swift)
SOURCES=(${SOURCES:#Sources/CodexPetEnergy/main.swift})
swiftc -swift-version 5 -parse-as-library -sdk "$SDK" -module-cache-path "$MODULE_CACHE" \
    "${SOURCES[@]}" Tests/AutoHideObserverTests.swift -o "$TEST_BINARY"
"$TEST_BINARY"
