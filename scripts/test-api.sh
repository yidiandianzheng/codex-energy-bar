#!/bin/zsh
# 本地只读 HTTP API 端到端回归。
# 覆盖：只绑 127.0.0.1、只接受 GET/HEAD、应用未运行时一律 503、未知路径 404、
# days 越界 400、字段与 CLI 同源、pid/状态文件写在指定目录并在 stop 后清理。
# 端口向系统现要一个空闲口，不碰默认的 19849，避免影响正在使用的实例。
set -euo pipefail
ROOT_DIR="${0:A:h:h}"
FAILURES=0

# 优先用本仓库刚构建的 release 二进制（被测代码），再退到已安装 App。
BIN="${CODEX_PET_ENERGY_BIN:-}"
if [[ -z "$BIN" ]]; then
    for candidate in "$ROOT_DIR/.build/release/CodexPetEnergy" \
                     "$HOME/Applications/算力环.app/Contents/MacOS/CodexPetEnergy"; do
        if [[ -x "$candidate" ]]; then BIN="$candidate"; break; fi
    done
fi
if [[ ! -x "$BIN" ]]; then
    print -r -- "api: FAIL 找不到可执行文件，先跑 zsh scripts/build-app.sh"
    exit 1
fi
if ! command -v curl >/dev/null || ! command -v python3 >/dev/null; then
    print -r -- "api: FAIL 需要 curl 与 python3 才能跑本回归"
    exit 1
fi

pick_port() { python3 -c 'import socket; s = socket.socket(); s.bind(("127.0.0.1", 0)); print(s.getsockname()[1]); s.close()'; }

WORK=$(mktemp -d "${TMPDIR:-/tmp}/compute-ring-api.XXXXXX")
OFFLINE_DIR="$WORK/offline"
LIVE_DIR="$WORK/live"
NO_APP="$WORK/no-app"
mkdir -p "$OFFLINE_DIR" "$LIVE_DIR" "$NO_APP"
OFFLINE_PORT=$(pick_port)
LIVE_PORT=0

fail() { print -r -- "api: FAIL $1"; FAILURES=$((FAILURES + 1)); }
note() { print -r -- "api: SKIP $1"; }
ok() { print -r -- "api: ok — $1"; }

expect_code() { # route want [method] [port]
    local route="$1" want="$2" method="${3:-GET}" port="${4:-$OFFLINE_PORT}" got
    got=$(curl -s -o /dev/null -w '%{http_code}' -X "$method" --max-time 5 \
              "http://127.0.0.1:$port$route" 2>/dev/null || echo 000)
    if [[ "$got" == "$want" ]]; then ok "$method $route → $got"
    else fail "$method $route → $got，期望 $want"; fi
}

expect_field() { # url want expression(port-env 里已选好)
    local url="$1" want="$2" expr="$3" got
    got=$(curl -s --max-time 5 "$url" | PY_EXPR="$expr" python3 -c '
import json, os, sys
raw = sys.stdin.read()
try:
    data = json.loads(raw)
except Exception:
    data = None
try:
    print(eval(os.environ["PY_EXPR"], {"data": data, "raw": raw, "json": json}))
except Exception as error:
    print("error: %s" % error)
' 2>/dev/null || echo unreadable)
    if [[ "$got" == "$want" ]]; then ok "$url → $got"
    else fail "$url 期望 $want，实得 $got（表达式：$expr）"; fi
}

expect_cli() { # args want label
    local args="$1" want="$2" label="$3" out
    out=$("$BIN" --cli ${(z)args} 2>&1 || true)
    if [[ "$out" == *"$want"* ]]; then ok "$label"
    else fail "$label：输出里没有「$want」→ $out"; fi
}

start_api() { # dir port
    local dir="$1" port="$2" out
    out=$(CODEX_PET_ENERGY_API_DIR="$dir" CODEX_PET_ENERGY_API_PORT="$port" "$BIN" --cli api start 2>&1 || true)
    print -r -- "$out" | python3 -c '
import json, sys
payload = json.load(sys.stdin)
assert payload.get("ok") is True, payload
assert payload.get("address") == "127.0.0.1", payload
print("api: ok — api start 返回 pid %s（%s:%s）" % (payload.get("pid"), payload["address"], payload["port"]))
' 2>/dev/null || fail "api start 失败：$out"
    out=$(CODEX_PET_ENERGY_API_DIR="$dir" CODEX_PET_ENERGY_API_PORT="$port" "$BIN" --cli api status 2>&1 || true)
    print -r -- "$out" | python3 -c '
import json, sys
payload = json.load(sys.stdin)
assert payload.get("running") is True, payload
assert payload.get("apiListening") is True, payload
assert payload.get("appRunning") in (True, False), payload
assert payload.get("readOnly") is True, payload
assert payload.get("address") == "127.0.0.1", payload
print("api: ok — api status 报告在监听，端点表 %d 条" % len(payload["endpoints"]))
' 2>/dev/null || fail "api status 显示实例未起来（$dir）：$out"
}

stop_api() { # dir port
    local dir="$1" port="$2"
    CODEX_PET_ENERGY_API_DIR="$dir" CODEX_PET_ENERGY_API_PORT="$port" "$BIN" --cli api stop >/dev/null 2>&1 || true
}

cleanup() {
    stop_api "$OFFLINE_DIR" "$OFFLINE_PORT"
    if [[ -n "${LIVE_STARTED:-}" ]]; then stop_api "$LIVE_DIR" "$LIVE_PORT"; fi
    rm -rf "$WORK" || true
}
trap cleanup EXIT

# 离线实例：控制目录是空的，等价于「应用没在运行」。
export CODEX_PET_ENERGY_CONTROL_DIR="$NO_APP"
print -r -- "api: 被测可执行文件 $BIN"
print -r -- "api: 离线实例 http://127.0.0.1:$OFFLINE_PORT（控制目录为空 = 应用未运行）"
start_api "$OFFLINE_DIR" "$OFFLINE_PORT"

# 1. 应用未运行：所有端点必须 503，不许返回猜测值。
for endpoint in /health /status /advice /quota /forecast /video "/usage/days?days=7" /export/usage.json /export/usage.csv; do
    expect_code "$endpoint" 503
done
BASE="http://127.0.0.1:$OFFLINE_PORT"
expect_field "$BASE/health" "False" "data[\"appRunning\"]"
expect_field "$BASE/health" "True" "data[\"apiListening\"]"
expect_field "$BASE/health" "1" "data[\"schemaVersion\"]"
expect_field "$BASE/health" "True" "data[\"buildDate\"] is None or (isinstance(data[\"buildDate\"], str) and len(data[\"buildDate\"]) == 10 and data[\"buildDate\"][4] == \"-\")"
expect_field "$BASE/health" "True" "\"error\" in data"
expect_field "$BASE/status" "算力环未运行，请先打开应用" "data[\"error\"]"
expect_field "$BASE/advice" "advise" "data[\"command\"]"

# 2. 方法限制：非 GET/HEAD 一律 405，并给出 Allow。
for pair in "POST /health" "PUT /status" "DELETE /quota" "PATCH /export/usage.json"; do
    expect_code "${pair#* }" 405 "${pair%% *}"
done
expect_code /health 503 HEAD
ALLOW=$(curl -s -o /dev/null -D - -X POST --max-time 5 "$BASE/status" | tr -d '\r' | awk -F': ' 'tolower($1)=="allow"{print $2}')
if [[ "$ALLOW" == "GET, HEAD" ]]; then ok "405 带 Allow: GET, HEAD"
else fail "405 的 Allow 头不对：「$ALLOW」"; fi

# 3. 路径与参数：未知路径 404，days 越界 400。
for endpoint in / /nope /refresh /night-watch /export/usage.xml; do
    expect_code "$endpoint" 404
done
for query in "days=0" "days=731" "days=abc" "days=-1"; do
    expect_code "/usage/days?$query" 400
done
expect_code "/usage/days?days=1" 503
expect_code "/usage/days?days=730" 503

# 4. 畸形请求行必须 400（curl 造不出来，用裸 socket）。
MALFORMED=$(python3 -c "
import socket
sock = socket.create_connection(('127.0.0.1', $OFFLINE_PORT), 3)
sock.sendall(b'GARBUGE\r\n\r\n')
sock.settimeout(3)
print(sock.recv(200).decode('utf-8', 'replace').splitlines()[0])
" 2>&1 || echo unreachable)
if [[ "$MALFORMED" == *" 400 "* ]]; then ok "畸形请求行 → 400"
else fail "畸形请求行未返回 400：$MALFORMED"; fi

# 5. 只绑回环：监听地址必须是 127.0.0.1，绝不能是 * / [::]。
LISTEN=$(lsof -nP -iTCP:"$OFFLINE_PORT" -sTCP:LISTEN 2>/dev/null || echo "")
print -r -- "api: lsof -nP -iTCP:$OFFLINE_PORT -sTCP:LISTEN ↓"
print -r -- "${LISTEN:-（lsof 无输出）}"
if [[ "$LISTEN" == *"127.0.0.1:$OFFLINE_PORT"* ]]; then ok "监听地址是 127.0.0.1:$OFFLINE_PORT"
else fail "未确认 127.0.0.1 监听"; fi
if [[ "$LISTEN" == *":$OFFLINE_PORT"* ]] && [[ "$LISTEN" == *" *:$(printf %s "$OFFLINE_PORT")"* ]]; then
    fail "端口绑到了通配地址"
else ok "未出现 *:$OFFLINE_PORT / [::]:$OFFLINE_PORT 通配监听"; fi

# 6. 状态文件写在指定目录，权限 0600；不装 launchd。
for file in api.pid api.json; do
    if [[ -e "$OFFLINE_DIR/$file" ]]; then ok "$file 写在实例目录"
    else fail "$file 缺失"; fi
done
if [[ -s "$OFFLINE_DIR/api.pid" ]]; then
    PID_TEXT=$(<"$OFFLINE_DIR/api.pid")
    if [[ "$LISTEN" == *"$PID_TEXT"* ]]; then ok "pid 文件进程 $PID_TEXT 即监听者"
    else fail "pid 文件与实际监听进程不一致：$PID_TEXT"; fi
    PERM=$(stat -f '%OLp' "$OFFLINE_DIR/api.pid")
    if [[ "${PERM#0}" == "600" ]]; then ok "api.pid 权限 $PERM"
    else fail "api.pid 权限是 $PERM"; fi
    PERM=$(stat -f '%OLp' "$OFFLINE_DIR/api.json")
    if [[ "${PERM#0}" == "600" ]]; then ok "api.json 权限 $PERM"
    else fail "api.json 权限是 $PERM"; fi
fi
if launchctl print "gui/$(id -u)" 2>/dev/null | grep -qi "CodexPetEnergy"; then
    fail "launchd 里出现了算力环服务，API 只允许按需启动"
else ok "未注册 launchd 常驻服务"; fi

# 6b. 不留孤儿：状态目录被外部清掉后，实例必须自己退出（没人能 stop 它）。
ORPHAN_DIR="$WORK/orphan"
ORPHAN_PORT=$((20000 + RANDOM % 20000))
mkdir -p "$ORPHAN_DIR"
start_api "$ORPHAN_DIR" "$ORPHAN_PORT"
rm -rf "$ORPHAN_DIR"
for _ in {1..40}; do
    lsof -nP -iTCP:"$ORPHAN_PORT" -sTCP:LISTEN >/dev/null 2>&1 || break
    sleep 0.5
done
if lsof -nP -iTCP:"$ORPHAN_PORT" -sTCP:LISTEN >/dev/null 2>&1; then
    fail "状态目录被删后仍留下孤儿监听进程 :$ORPHAN_PORT"
else ok "状态目录被删后实例自行退出，未留下孤儿进程"; fi

# 7. stop：进程退出、端口关闭、状态文件清理，status 如实报告。
stop_api "$OFFLINE_DIR" "$OFFLINE_PORT"
sleep 0.5
if [[ -e "$OFFLINE_DIR/api.pid" || -e "$OFFLINE_DIR/api.json" ]]; then fail "stop 后状态文件仍在"
else ok "stop 已清理 pid / 状态文件"; fi
if lsof -nP -iTCP:"$OFFLINE_PORT" -sTCP:LISTEN >/dev/null 2>&1; then fail "stop 后端口仍在监听"
else ok "stop 后端口已释放"; fi
CODEX_PET_ENERGY_API_DIR="$OFFLINE_DIR" CODEX_PET_ENERGY_API_PORT="$OFFLINE_PORT" \
    "$BIN" --cli api status | python3 -c '
import json, sys
payload = json.load(sys.stdin)
assert payload.get("running") is False, payload
assert payload.get("apiListening") is False, payload
# 桥已停：探不到应用，appRunning 必须如实给 null，不能冒充「应用没运行」。
assert payload.get("appRunning") is None, payload
print("api: ok — stop 后 api status 报告未运行")
' 2>/dev/null || fail "stop 后 api status 报告不如预期（running / apiListening / appRunning）"

# 8. 进程级命令不进 socket；help 与文档口径一致。
expect_cli help "energyctl api start|stop|status" "help 写了 api 子命令"
expect_cli help "energyctl mcp" "help 写了 mcp 子命令"
expect_cli help "energyctl advise" "help 写了 advise 子命令"
expect_cli help "energyctl video" "help 写了 video 子命令"

# 9. 正路径：应用真在运行、且已支持只读数据命令时，端点必须 200 并与 CLI 同源。
# 老版本 App 的 socket 不认 advise / quota / forecast，这种情况按未验证跳过，不算失败。
unset CODEX_PET_ENERGY_CONTROL_DIR
APP_SOCK="$HOME/Library/Caches/CodexPetEnergy/control/app.sock"
ADVICE_PROBE=$(env -u CODEX_PET_ENERGY_CONTROL_DIR "$BIN" --cli advise 2>/dev/null || true)
if [[ ! -S "$APP_SOCK" ]]; then
    note "算力环未运行（没找到 $APP_SOCK），HTTP 200 正路径与 CLI 同源比对未验证"
elif [[ "$ADVICE_PROBE" != *'"ok":true'* ]]; then
    note "运行中的算力环不支持 advise（需要安装本轮构建），HTTP 200 正路径未验证"
else
    ok "运行中的算力环已支持 advise"
    LIVE_PORT=$(pick_port)
    LIVE_STARTED=1
    start_api "$LIVE_DIR" "$LIVE_PORT"
    LIVE="http://127.0.0.1:$LIVE_PORT"
    for endpoint in /health /status /advice /quota /forecast /video "/usage/days?days=7" /export/usage.json /export/usage.csv; do
        expect_code "$endpoint" 200 GET "$LIVE_PORT"
    done
    expect_field "$LIVE/health" "True" "data[\"appRunning\"]"
    # /health 的 buildDate 必须是 yyyy-MM-dd 文本（与 /status、energyctl status 同格式）。
    # 版本值本身不比对：回归里的桥跑的是 .build/release 那份可执行文件，与正在运行的 App 不是同一个包。
    expect_field "$LIVE/health" "True" "data[\"buildDate\"] is None or (isinstance(data[\"buildDate\"], str) and len(data[\"buildDate\"]) == 10 and data[\"buildDate\"][4] == \"-\")"
    expect_field "$LIVE/status" "True" "data[\"buildDate\"] is None or (isinstance(data[\"buildDate\"], str) and len(data[\"buildDate\"]) == 10 and data[\"buildDate\"][4] == \"-\")"
    expect_field "$LIVE/advice" "1" "data[\"schemaVersion\"]"
    expect_field "$LIVE/advice" "True" "all(key in data for key in (\"ok\",\"generatedAt\",\"recommended\",\"headline\",\"detail\",\"levels\",\"headroom\",\"reason\"))"
    expect_field "$LIVE/status" "True" "\"advice\" in data.get(\"insights\", {})"
    expect_field "$LIVE/quota" "True" "all(a[\"metric\"] in (\"window\",\"balance\",\"points\",\"unavailable\") for a in data[\"accounts\"])"
    expect_field "$LIVE/quota" "True" "all(not a.get(\"crossAccountComparable\", False) for a in data[\"accounts\"] if a[\"metric\"] != \"window\")"
    # 第 1 批口径修正的现场验证：非窗口账户绝不带 usedPercent / 余量百分比。
    expect_field "$LIVE/quota" "True" "not any(\"usedPercent\" in a or \"mostConstrainedUsedPercent\" in a for a in data[\"accounts\"] if a[\"metric\"] in (\"balance\",\"points\",\"unavailable\"))"
    expect_field "$LIVE/quota" "True" "all((\"runwayDays\" in a[\"balance\"]) for a in data[\"accounts\"] if a[\"metric\"] == \"balance\")"
    # 长窗口才是换账户的依据：headroom 引用的窗口必须存在。
    expect_field "$LIVE/advice" "True" "data[\"headroom\"] is None or data[\"headroom\"][\"constrainedWindowKey\"] in [w[\"key\"] for a in data[\"accounts\"] for w in a.get(\"windows\", [])]"
    expect_field "$LIVE/forecast" "True" "all(\"windowLengthSeconds\" in w and \"pace\" in w for w in data[\"windows\"])"
    # 视频算力：三个平台按固定顺序输出，真实零余额有效，失败时不填零。
    expect_field "$LIVE/video" "True" "data[\"ok\"] is True and data[\"readOnly\"] is True and data[\"schemaVersion\"] == 2"
    expect_field "$LIVE/video" "True" "[p[\"id\"] for p in data[\"platforms\"]] == [\"libtv\",\"xiaoyunque\",\"xinpianchang\"]"
    expect_field "$LIVE/video" "True" "all(p[\"state\"] in (\"loading\",\"ok\",\"unconfigured\",\"failed\",\"stale\") and isinstance(p.get(\"quotes\"), list) for p in data[\"platforms\"])"
    expect_field "$LIVE/video" "True" "all(\"localBalance\" not in p and \"running\" not in p for p in data[\"platforms\"])"
    expect_field "$LIVE/video" "True" "all(isinstance((p.get(\"balance\") or {}).get(\"points\"), (int, float)) and p[\"balance\"][\"points\"] >= 0 for p in data[\"platforms\"] if p[\"state\"] == \"ok\")"
    expect_field "$LIVE/video" "True" "all(p.get(\"balance\") is None or p[\"balance\"].get(\"points\") is None for p in data[\"platforms\"] if p[\"state\"] in (\"loading\",\"unconfigured\",\"failed\"))"
    expect_field "$LIVE/video" "True" "all(all(k in p[\"balance\"] for k in (\"nextUpdateAt\",\"updateText\",\"updateIsEstimated\",\"updateCountdownText\")) for p in data[\"platforms\"] if p.get(\"balance\"))"
    expect_field "$LIVE/video" "True" "all(all(q[\"minutesRemaining\"] is None or q[\"minutesRemaining\"] >= 0 for q in p[\"quotes\"]) for p in data[\"platforms\"])"
    expect_field "$LIVE/status" "True" "\"videoCompute\" in data and data[\"videoCompute\"][\"schemaVersion\"] == 2"
    # CSV 正文原样输出（带 BOM），不是套一层 JSON。
    CSV_HEAD=$(curl -s --max-time 5 "$LIVE/export/usage.csv" | head -c 3 | xxd -p)
    if [[ "$CSV_HEAD" == "efbbbf" ]]; then ok "CSV 导出保留 UTF-8 BOM 正文"
    else fail "CSV 导出正文异常：$CSV_HEAD"; fi
    JSON_OK=$(curl -s --max-time 5 "$LIVE/export/usage.json" | python3 -c 'import json,sys; json.load(sys.stdin); print("yes")' 2>/dev/null || echo no)
    if [[ "$JSON_OK" == "yes" ]]; then ok "JSON 导出是合法归档正文"
    else fail "JSON 导出不是合法 JSON"; fi
    # 正文与 CLI 逐字节相同：任何一段截断（连 BOM 一起丢）都会在这里暴露。
    for pair in "csv /export/usage.csv" "json /export/usage.json"; do
        FORMAT="${pair%% *}"; ROUTE="${pair#* }"
        HTTP_SUM=$(curl -s --max-time 5 "$LIVE$ROUTE" | shasum -a 256 | awk '{print $1}')
        CLI_SUM=$("$BIN" --cli usage "$FORMAT" \
            | python3 -c 'import json,sys; sys.stdout.buffer.write(json.load(sys.stdin)["content"].encode("utf-8"))' \
            | shasum -a 256 | awk '{print $1}')
        HTTP_BYTES=$(curl -s --max-time 5 "$LIVE$ROUTE" | wc -c | tr -d ' ')
        CLI_BYTES=$("$BIN" --cli usage "$FORMAT" | python3 -c 'import json,sys; print(len(json.load(sys.stdin)["content"].encode("utf-8")))')
        if [[ "$HTTP_SUM" == "$CLI_SUM" && "$HTTP_BYTES" == "$CLI_BYTES" ]]; then
            ok "$FORMAT 导出正文与 CLI 逐字节同源（$HTTP_BYTES 字节）"
        else
            fail "$FORMAT 导出正文与 CLI 不一致：HTTP ${HTTP_BYTES}B/$HTTP_SUM vs CLI ${CLI_BYTES}/$CLI_SUM"
        fi
    done
    # 响应不得带出凭据与本机路径。
    for endpoint in /status /advice /quota /forecast /video; do
        LEAK=$(curl -s --max-time 5 "$LIVE$endpoint" | python3 -c '
import sys
text = sys.stdin.read().lower()
marks = ("authorization", "cookie", "api_key", "accesstoken", "/users/", "/volumes/")
print("leak:" + ",".join(m for m in marks if m in text) if any(m in text for m in marks) else "clean")
' 2>/dev/null || echo unreadable)
        if [[ "$LEAK" == "clean" ]]; then ok "$endpoint 响应未出现凭据 / 本机路径"
        else fail "$endpoint 响应疑似泄漏：$LEAK"; fi
    done
    # CLI 与 HTTP 必须同源：同一份数据，字段一致。
    expect_cli advise '"schemaVersion":1' "energyctl advise 输出 schemaVersion 1"
    stop_api "$LIVE_DIR" "$LIVE_PORT"
    if [[ -e "$LIVE_DIR/api.pid" ]]; then fail "现场实例 stop 后仍留 pid"; else ok "现场实例已停止"; fi
fi

if (( FAILURES > 0 )); then
    print -r -- "api: FAIL（$FAILURES 项）"
    exit 1
fi
print -r -- "api: PASS"
