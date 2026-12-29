#!/bin/zsh
# 视频算力 fixture 回归：只编译纯模型 / 解析 / payload 文件，不依赖 SwiftUI。
# 与 scripts/test-quota-semantics.sh 一样用 swiftc 独立编译，避免跑整包构建。
set -euo pipefail
ROOT_DIR="${0:A:h:h}"
TEST_DIR=$(mktemp -d "${TMPDIR:-/tmp}/compute-ring-video-compute.XXXXXX")
trap 'rm -rf "$TEST_DIR"' EXIT
cp "$ROOT_DIR/Tests/VideoComputeTests.swift" "$TEST_DIR/main.swift"
SWIFT_ARGS=(-swift-version 5 -sdk "${CODEX_PET_ENERGY_SDK:-$(xcrun --show-sdk-path)}")
MODULE_CACHE="${CODEX_PET_ENERGY_MODULE_CACHE:-$TEST_DIR/clang}"
mkdir -p "$MODULE_CACHE"
swiftc "${SWIFT_ARGS[@]}" -module-cache-path "$MODULE_CACHE" \
  "$ROOT_DIR/Sources/CodexPetEnergy/CreditAlert.swift" \
  "$ROOT_DIR/Sources/CodexPetEnergy/VideoCreditConversion.swift" \
  "$ROOT_DIR/Sources/CodexPetEnergy/VideoPlatformReferencePrice.swift" \
  "$ROOT_DIR/Sources/CodexPetEnergy/VideoComputeModels.swift" \
  "$ROOT_DIR/Sources/CodexPetEnergy/LibTVVideoComputeClient.swift" \
  "$ROOT_DIR/Sources/CodexPetEnergy/XiaoyunqueVideoComputeParsing.swift" \
  "$ROOT_DIR/Sources/CodexPetEnergy/VideoBalanceCommand.swift" \
  "$ROOT_DIR/Sources/CodexPetEnergy/VideoWebObservation.swift" \
  "$ROOT_DIR/Sources/CodexPetEnergy/XinpianchangVideoComputeClient.swift" \
  "$ROOT_DIR/Sources/CodexPetEnergy/XiaoyunqueVideoComputeClient.swift" \
  "$ROOT_DIR/Sources/CodexPetEnergy/VideoComputeMonitor.swift" \
  "$TEST_DIR/main.swift" -o "$TEST_DIR/video-compute-tests"
"$TEST_DIR/video-compute-tests"
