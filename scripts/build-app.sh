#!/bin/zsh
set -euo pipefail

ROOT_DIR="${0:A:h:h}"
APP_NAME="算力环"
BUILD_DIR="${CODEX_PET_ENERGY_BUILD_DIR:-$HOME/Library/Caches/CodexPetEnergy}"
APP_DIR="$BUILD_DIR/$APP_NAME.app"

cd "$ROOT_DIR"
CONFIGURATION="${CODEX_PET_ENERGY_BUILD_CONFIGURATION:-release}"
case "$CONFIGURATION" in
    release) BUILD_ARGS=(-c release -j 1 --disable-index-store --build-system native) ;;
    debug) BUILD_ARGS=(-c debug -j 1 --disable-index-store -Xswiftc -disable-batch-mode) ;;
    *) echo "CODEX_PET_ENERGY_BUILD_CONFIGURATION must be release or debug" >&2; exit 1 ;;
esac
if [[ -n "${CODEX_PET_ENERGY_MODULE_CACHE:-}" ]]; then
    BUILD_ARGS+=(-Xswiftc -module-cache-path -Xswiftc "$CODEX_PET_ENERGY_MODULE_CACHE")
fi
# Nested sandbox environments (CI/agent runners) cannot apply SwiftPM's own
# build sandbox; opt out explicitly instead of patching the script per run.
if [[ "${CODEX_PET_ENERGY_DISABLE_SANDBOX:-0}" == "1" ]]; then
    BUILD_ARGS+=(--disable-sandbox)
fi
SDK="${CODEX_PET_ENERGY_SDK:-$(xcrun --show-sdk-path)}"
BUILD_ARGS+=(--sdk "$SDK")
if [[ -n "${CODEX_PET_ENERGY_SWIFT_BUILD_PATH:-}" ]]; then
    BUILD_ARGS+=(--scratch-path "$CODEX_PET_ENERGY_SWIFT_BUILD_PATH")
fi
swift build "${BUILD_ARGS[@]}"
BIN_DIR=$(swift build "${BUILD_ARGS[@]}" --show-bin-path)

rm -rf "$APP_DIR"
mkdir -p "$APP_DIR/Contents/MacOS" "$APP_DIR/Contents/Resources"
cp "$BIN_DIR/CodexPetEnergy" "$APP_DIR/Contents/MacOS/CodexPetEnergy"
cp "$ROOT_DIR/Resources/AppIcon.icns" "$APP_DIR/Contents/Resources/AppIcon.icns"
cp "$ROOT_DIR/Resources/VideoHeatSnapshot.json" "$APP_DIR/Contents/Resources/"
cp "$ROOT_DIR/Resources/AppLogo.png" "$APP_DIR/Contents/Resources/AppLogo.png"
cp "$ROOT_DIR/Resources/Info.plist" "$APP_DIR/Contents/Info.plist"
# 只随包交付当前版本标题下的首组变更条目。维护及现场核查记录保留在仓库。
VERSION=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$APP_DIR/Contents/Info.plist")
BUILD=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$APP_DIR/Contents/Info.plist")
awk -v marker="（v$VERSION · 第 $BUILD 版）" '
    /^## / { if (section) exit; section = index($0, marker) > 0; next }
    section && /^- / { print substr($0, 3); printed = 1; next }
    section && (printed || NF) { exit }
' "$ROOT_DIR/CHANGELOG.md" > "$APP_DIR/Contents/Resources/ReleaseNotes.txt"

# 构建日期写进 App 包，标题栏与「关于」用它显示“构建 2026-10-23”。
# 源码里的 Info.plist 不写死日期，方便复现构建；需要指定日期时用 CODEX_PET_ENERGY_BUILD_DATE。
BUILD_DATE="${CODEX_PET_ENERGY_BUILD_DATE:-$(TZ=Asia/Shanghai date +%Y-%m-%d)}"
/usr/libexec/PlistBuddy -c "Delete :CFBundleBuildDate" "$APP_DIR/Contents/Info.plist" 2>/dev/null || true
/usr/libexec/PlistBuddy -c "Add :CFBundleBuildDate string $BUILD_DATE" "$APP_DIR/Contents/Info.plist"
xattr -cr "$APP_DIR"
codesign --force --deep --sign - "$APP_DIR"
xattr -cr "$APP_DIR"
codesign --verify --deep --strict "$APP_DIR"

echo "$APP_DIR"
