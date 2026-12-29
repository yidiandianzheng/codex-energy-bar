#!/bin/zsh
# 专注倒计时状态机回归（WorkSession）
# 纯 Foundation 逻辑，默认 SDK 即可；沙箱内需 --disable-sandbox。
set -euo pipefail
ROOT_DIR="${0:A:h:h}"
TEST_DIR=$(mktemp -d "${TMPDIR:-/tmp}/codex-energy-focus.XXXXXX")
MODULE_CACHE=$(mktemp -d "${TMPDIR:-/tmp}/codex-energy-focus-clang.XXXXXX")
trap 'rm -rf "$TEST_DIR" "$MODULE_CACHE"' EXIT
cp "$ROOT_DIR/Tests/WorkSessionTests.swift" "$TEST_DIR/main.swift"
/usr/bin/sqlite3 -bail "$TEST_DIR/BreakKnowledge.sqlite" < "$ROOT_DIR/Resources/BreakKnowledge.sql"
SWIFT_ARGS=(-swift-version 5)
if [[ -n "${CODEX_PET_ENERGY_SDK:-}" ]]; then
    SWIFT_ARGS+=(-sdk "$CODEX_PET_ENERGY_SDK")
fi
swiftc "${SWIFT_ARGS[@]}" \
    -module-cache-path "$MODULE_CACHE" \
    "$ROOT_DIR/Sources/CodexPetEnergy/WorkSession.swift" \
    "$ROOT_DIR/Sources/CodexPetEnergy/SchoolBell.swift" \
    "$ROOT_DIR/Sources/CodexPetEnergy/BreakSlogan.swift" \
    "$ROOT_DIR/Sources/CodexPetEnergy/BreakKnowledge.swift" \
    "$TEST_DIR/main.swift" -o "$TEST_DIR/focus-tests"
"$TEST_DIR/focus-tests"
