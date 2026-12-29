#!/bin/zsh
set -euo pipefail

ROOT_DIR="${0:A:h:h}"
APP_NAME="算力环"
BUILD_DIR="${CODEX_PET_ENERGY_BUILD_DIR:-$HOME/Library/Caches/CodexPetEnergy/build.noindex}"
APP_DIR="$BUILD_DIR/$APP_NAME.app"

cd "$ROOT_DIR"
INSTALL_APP="$HOME/Applications/$APP_NAME.app"
if [[ -L "$APP_DIR" || "${APP_DIR:A}" == "${INSTALL_APP:A}" || "${APP_DIR:A}" == "${INSTALL_APP:A}/"* ]]; then
    echo "构建目录不能指向安装版或符号链接，请另选 CODEX_PET_ENERGY_BUILD_DIR" >&2
    exit 1
fi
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

if [[ -e "$APP_DIR" ]]; then
    # 重用输出目录时也保留上一次构建，防止误删安装版、其他应用或尚在运行的包。
    [[ ! -L "$APP_DIR" && -d "$APP_DIR" && ! "$APP_DIR" -ef "$INSTALL_APP" &&
       "$(/usr/bin/plutil -extract CFBundleIdentifier raw -o - "$APP_DIR/Contents/Info.plist")" == com.local.codex-pet-energy ]] ||
        { echo "拒绝覆盖非构建包 $APP_DIR" >&2; exit 1; }
    # macOS 上 +D 有部分匹配时也会返回 1，必须同时检查输出。
    OPEN_STATUS=0
    OPEN_FILES=$(/usr/sbin/lsof -nP -Fn +D "$APP_DIR" 2>&1) || OPEN_STATUS=$?
    if [[ -n "$OPEN_FILES" || "$OPEN_STATUS" != 1 ]]; then
        echo "旧构建仍在使用或状态无法确认，已保留 $APP_DIR" >&2
        exit 1
    fi
    HISTORY="$BUILD_DIR/.build-history.noindex"
    [[ ! -L "$HISTORY" ]] || { echo "备份目录不能指向符号链接" >&2; exit 1; }
    mkdir -p "$HISTORY"
    PREVIOUS="$(mktemp -d "$HISTORY/build-XXXXXXXX")/previous.bundle"
    /bin/mv -n "$APP_DIR" "$PREVIOUS"
    [[ ! -e "$APP_DIR" && -d "$PREVIOUS" ]] || { echo "旧构建备份未完成" >&2; exit 1; }
fi
mkdir -p "$APP_DIR/Contents/MacOS" "$APP_DIR/Contents/Resources"
cp "$BIN_DIR/CodexPetEnergy" "$APP_DIR/Contents/MacOS/CodexPetEnergy"
cp "$ROOT_DIR/Resources/AppIcon.icns" "$APP_DIR/Contents/Resources/AppIcon.icns"
cp "$ROOT_DIR/Resources/VideoHeatSnapshot.json" "$APP_DIR/Contents/Resources/"
/usr/bin/sqlite3 -bail "$APP_DIR/Contents/Resources/BreakKnowledge.sqlite" < "$ROOT_DIR/Resources/BreakKnowledge.sql"
ditto "$ROOT_DIR/Resources/Sounds" "$APP_DIR/Contents/Resources/Sounds"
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
