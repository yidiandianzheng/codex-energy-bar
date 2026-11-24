#!/bin/zsh
# 侧边条（rail）视频算力区契约：只跑 MiniLayoutSnapshots 的 rail 部分。
# 编译参数与 scripts/test-mini-layout.sh 完全一致，但走 --rail-only 入口：
# 既有的横条列宽断言（Tests/MiniLayoutSnapshots.swift:178，与本任务无关）用 precondition
# 中止进程，会让整包 mini-layout 跑不到后面的 rail 契约，所以这里单独留一个可复现入口。
set -euo pipefail
ROOT_DIR="${0:A:h:h}"
cd "$ROOT_DIR"
SDK="${CODEX_PET_ENERGY_SDK:-$(xcrun --show-sdk-path)}"
TEST_BINARY=$(mktemp -t codex-rail-video)
MODULE_CACHE=$(mktemp -d -t codex-rail-video-clang)
trap 'rm -f "$TEST_BINARY"; rm -rf "$MODULE_CACHE"' EXIT
SOURCES=(Sources/CodexPetEnergy/*.swift)
SOURCES=(${SOURCES:#Sources/CodexPetEnergy/main.swift})
swiftc -parse-as-library -sdk "$SDK" -module-cache-path "$MODULE_CACHE" "${SOURCES[@]}" Tests/MiniLayoutSnapshots.swift -o "$TEST_BINARY"
"$TEST_BINARY" --rail-only
