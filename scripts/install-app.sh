#!/bin/zsh
set -euo pipefail

ROOT_DIR="${0:A:h:h}"
cd "$ROOT_DIR"
SOURCE_APP="${CODEX_PET_ENERGY_BUILD_DIR:-$HOME/Library/Caches/CodexPetEnergy/build.noindex}/算力环.app"
INSTALL_DIR="$HOME/Applications"
INSTALLED_APP="$INSTALL_DIR/算力环.app"
HISTORY="$INSTALL_DIR/.算力环历史.noindex"
LSREGISTER="/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"

check_app() {
    local app="$1" info="$1/Contents/Info.plist"
    [[ -d "$app" && ! -L "$app" && ! -L "$app/Contents" && ! -L "$info" &&
       ! -L "$app/Contents/MacOS" && ! -L "$app/Contents/MacOS/CodexPetEnergy" &&
       -x "$app/Contents/MacOS/CodexPetEnergy" &&
       "$(/usr/bin/plutil -extract CFBundleIdentifier raw -o - "$info")" == com.local.codex-pet-energy &&
       "$(/usr/bin/plutil -extract CFBundleExecutable raw -o - "$info")" == CodexPetEnergy ]] &&
        /usr/bin/codesign --verify --deep --strict "$app"
}

verify_copy() {
    check_app "$1" && /usr/bin/cmp -s "$SOURCE_APP/Contents/MacOS/CodexPetEnergy" "$1/Contents/MacOS/CodexPetEnergy"
}

# 只退出当前用户从正式路径启动的进程，不影响同名测试进程。
stop_installed_app() {
    local pid pids attempt exe="$INSTALLED_APP/Contents/MacOS/CodexPetEnergy"
    pids=$(/usr/bin/pgrep -x -u "$UID" CodexPetEnergy) || [[ $? == 1 ]] ||
        { echo "无法确认安装版运行状态，原包保留" >&2; exit 1; }
    for pid in ${(f)pids}; do
        [[ "$(/bin/ps -ww -p "$pid" -o comm=)" == "$exe" ]] || continue
        /bin/kill -TERM "$pid"
        for attempt in {1..100}; do
            [[ "$(/bin/ps -ww -p "$pid" -o comm=)" == "$exe" ]] || break
            sleep 0.1
        done
        [[ "$(/bin/ps -ww -p "$pid" -o comm=)" != "$exe" ]] ||
            { echo "安装版尚未退出，原包保留" >&2; exit 1; }
    done
}

# macOS 同盘原子交换。更新时旧包直接进入 previous.bundle，首次安装禁止覆盖。
replace_app() {
    /usr/bin/python3 -I -B - "$1" "$2" "$3" <<'PY'
import ctypes
import os
import sys

source, target, mode = sys.argv[1:]
# 两个标准包只交换已签名的 Contents，保留 Spotlight、Dock 和别名记住的安装目录。
# 包顶层有其他文件时仍整体交换，不拆散原包。回退时使用相同判断。
if mode == "swap" and all(os.listdir(p) == ["Contents"] for p in (source, target)):
    source, target = (os.path.join(p, "Contents") for p in (source, target))
rename = ctypes.CDLL(None, use_errno=True).renamex_np
rename.argtypes = [ctypes.c_char_p, ctypes.c_char_p, ctypes.c_uint]
RENAME_SWAP, RENAME_EXCL, RENAME_NOFOLLOW_ANY = 0x02, 0x04, 0x10
flags = {"swap": RENAME_SWAP, "new": RENAME_EXCL}[mode] | RENAME_NOFOLLOW_ANY
if rename(os.fsencode(source), os.fsencode(target), flags) != 0:
    error = ctypes.get_errno()
    raise OSError(error, os.strerror(error))
PY
}

[[ ! -L "$INSTALL_DIR" && ! -L "$INSTALLED_APP" && ! -L "$HISTORY" ]] ||
    { echo "安装路径或备份路径含符号链接，已退出" >&2; exit 1; }
if (( $# == 0 )); then
    "$ROOT_DIR/scripts/build-app.sh" >/dev/null
elif (( $# == 2 )) && [[ "$1" == --verified-cdhash && ${#2} == 40 && "$2" != *[^0-9a-f]* ]]; then
    # 原样安装通过自测的构建。签名覆盖程序、Info.plist 和资源清单。
    [[ "${SOURCE_APP:A}" != "${INSTALLED_APP:A}" && "${SOURCE_APP:A}" != "${INSTALLED_APP:A}/"* ]] ||
        { echo "构建目录不能指向安装版" >&2; exit 1; }
    ACTUAL_HASH=$(/usr/bin/codesign -dvvv "$SOURCE_APP" 2>&1 | /usr/bin/awk -F= '/^CDHash=/ {print $2}')
    [[ "$ACTUAL_HASH" == "$2" ]] || { echo "候选包与自测签名不一致，保留安装版" >&2; exit 1; }
else
    echo "用法 $0 [--verified-cdhash 已验证构建的CDHash]" >&2
    exit 2
fi
check_app "$SOURCE_APP" || { echo "构建包校验失败" >&2; exit 1; }
MODE=new
OLD_BUILD=first
if [[ -e "$INSTALLED_APP" ]]; then
    check_app "$INSTALLED_APP" || { echo "安装路径现有应用校验失败，原包保留" >&2; exit 1; }
    OLD_BUILD=$(/usr/bin/plutil -extract CFBundleVersion raw -o - "$INSTALLED_APP/Contents/Info.plist")
    [[ "$OLD_BUILD" == <-> ]] || { echo "旧构建号无效" >&2; exit 1; }
    MODE=swap
fi
mkdir -p "$HISTORY"
WORK_DIR="$(mktemp -d "$HISTORY/$OLD_BUILD-XXXXXXXX")"
PREVIOUS="$WORK_DIR/previous.bundle"
/usr/bin/ditto "$SOURCE_APP" "$PREVIOUS"
verify_copy "$PREVIOUS" || { echo "安装前校验失败，原包保留" >&2; exit 1; }
if [[ "$MODE" == swap ]]; then
    stop_installed_app
fi
replace_app "$PREVIOUS" "$INSTALLED_APP" "$MODE"
if ! verify_copy "$INSTALLED_APP"; then
    echo "安装校验失败，正在还原，备份目录 $WORK_DIR" >&2
    replace_app "$INSTALLED_APP" "$PREVIOUS" "$MODE"
    exit 1
fi
if [[ "$MODE" == swap ]]; then
    echo "旧版已保留在 $PREVIOUS" >&2
    /usr/bin/mdimport -i "$PREVIOUS" >/dev/null || echo "提示：旧版索引刷新未确认" >&2
else
    rmdir "$WORK_DIR"
fi
"$LSREGISTER" -u "${SOURCE_APP:A}" >/dev/null || echo "提示：构建目录的系统登记未确认" >&2
# 隔离构建安装完毕后仅保留可恢复包，避免系统重新登记第二份同名应用。
BUILD_ARCHIVE="${SOURCE_APP:h}/.build-history.noindex"
if [[ "${SOURCE_APP:h}" == *.noindex && ! -L "$BUILD_ARCHIVE" ]] &&
    mkdir -p "$BUILD_ARCHIVE" &&
    SAVED_BUILD="$(mktemp -d "$BUILD_ARCHIVE/installed-XXXXXXXX")" &&
    /bin/mv -n "$SOURCE_APP" "$SAVED_BUILD/previous.bundle"; then
    echo "已验构建归入 $SAVED_BUILD/previous.bundle" >&2
elif [[ "${SOURCE_APP:h}" == *.noindex ]]; then
    echo "提示：构建副本未归入历史目录，请检查 $SOURCE_APP" >&2
fi
"$LSREGISTER" -f "$INSTALLED_APP" >/dev/null || echo "提示：系统应用登记未确认" >&2
/usr/bin/mdimport -i "$INSTALLED_APP" >/dev/null || echo "提示：安装版索引刷新未确认" >&2

LEGACY_APP="$INSTALL_DIR/Ai算力监控.app"
if [[ -d "$LEGACY_APP" ]]; then
    echo "提示：检测到旧名应用 $LEGACY_APP，已原样保留。请检查登录项路径。" >&2
fi

echo "$INSTALLED_APP"
