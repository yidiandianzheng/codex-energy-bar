#!/bin/zsh
# MCP stdio 回归：JSON-RPC 一行一条、stdout 只有协议消息、日志走 stderr、
# 工具表只有那七个只读工具、应用未运行时给可读的工具级错误。
set -euo pipefail
ROOT_DIR="${0:A:h:h}"

# 优先用本仓库刚构建的 release 二进制（被测代码），再退到已安装 App。
BIN="${CODEX_PET_ENERGY_BIN:-}"
if [[ -z "$BIN" ]]; then
    for candidate in "$ROOT_DIR/.build/release/CodexPetEnergy" \
                     "$HOME/Applications/算力环.app/Contents/MacOS/CodexPetEnergy"; do
        if [[ -x "$candidate" ]]; then BIN="$candidate"; break; fi
    done
fi
if [[ ! -x "$BIN" ]]; then
    print -r -- "mcp: FAIL 找不到可执行文件，先跑 zsh scripts/build-app.sh"
    exit 1
fi
if ! command -v python3 >/dev/null; then
    print -r -- "mcp: FAIL 需要 python3 才能跑本回归"
    exit 1
fi

WORK=$(mktemp -d "${TMPDIR:-/tmp}/compute-ring-mcp.XXXXXX")
NO_APP="$WORK/no-app"
mkdir -p "$NO_APP"
trap 'rm -rf "$WORK"' EXIT

# 「应用未运行」分支：把控制目录指到空目录，不必关掉真实 App。
REQUESTS="$WORK/requests.jsonl"
cat > "$REQUESTS" <<'EOF'
{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2024-11-05","capabilities":{},"clientInfo":{"name":"regression","version":"0"}}}
{"jsonrpc":"2.0","method":"notifications/initialized"}
{"jsonrpc":"2.0","id":2,"method":"ping"}
{"jsonrpc":"2.0","id":3,"method":"tools/list"}
{"jsonrpc":"2.0","id":4,"method":"tools/call","params":{"name":"get_advice","arguments":{}}}
{"jsonrpc":"2.0","id":5,"method":"tools/call","params":{"name":"get_status","arguments":{}}}
{"jsonrpc":"2.0","id":6,"method":"tools/call","params":{"name":"get_usage_days","arguments":{"days":"7"}}}
{"jsonrpc":"2.0","id":7,"method":"tools/call","params":{"name":"get_usage_days","arguments":{"days":"9999"}}}
{"jsonrpc":"2.0","id":8,"method":"tools/call","params":{"name":"export_usage","arguments":{"format":"xml"}}}
{"jsonrpc":"2.0","id":9,"method":"tools/call","params":{"name":"set_mode","arguments":{}}}
{"jsonrpc":"2.0","id":10,"method":"resources/list"}
{"jsonrpc":"2.0","id":11,"method":"tools/call","params":{"name":"export_usage","arguments":{"format":"csv"}}}
{"jsonrpc":"2.0","id":12,"method":"tools/call","params":{"name":"export_usage","arguments":{"format":"json"}}}
{"jsonrpc":"2.0","id":13,"method":"tools/call","params":{"name":"get_video_compute","arguments":{}}}
{"not json"}
EOF

OUT="$WORK/stdout.jsonl"
ERR="$WORK/stderr.log"
CODEX_PET_ENERGY_CONTROL_DIR="$NO_APP" "$BIN" --mcp < "$REQUESTS" > "$OUT" 2> "$ERR"
print -r -- "mcp: 被测可执行文件 $BIN"
if grep -vqE '^\{' "$OUT"; then
    print -r -- "mcp: FAIL stdout 里出现了非 JSON-RPC 行（日志必须走 stderr）"
    sed -n '1,5p' "$OUT"
    exit 1
fi
print -r -- "mcp: ok — stdout 每行都是 JSON 对象，没有日志混入"
print -r -- "mcp: —— 离线 transcript（stdout 原文）——"
sed 's/^/  /' "$OUT"

# 应用真在运行时，再跑一遍取真实工具结果。
APP_SOCK="$HOME/Library/Caches/CodexPetEnergy/control/app.sock"
LIVE_OUT=""
if [[ -S "$APP_SOCK" ]] && [[ "$(env -u CODEX_PET_ENERGY_CONTROL_DIR "$BIN" --cli advise 2>/dev/null || true)" == *'"ok":true'* ]]; then
    LIVE_OUT="$WORK/live.jsonl"
    "$BIN" --mcp < "$REQUESTS" > "$LIVE_OUT" 2>> "$ERR"
    print -r -- "mcp: —— 在线 transcript 中的 get_advice 响应 ——"
    print -r -- "$(sed -n '5p' "$LIVE_OUT" | python3 -c 'import json,sys; print(json.dumps(json.load(sys.stdin), ensure_ascii=False)[:4000])')"
else
    print -r -- "mcp: SKIP 运行中的算力环不支持 advise，在线工具结果未验证"
fi

TRANSCRIPT="$OUT" LIVE="$LIVE_OUT" ERRLOG="$ERR" MCPBIN="$BIN" REQFILE="$REQUESTS" python3 <<'PY'
import json, os, subprocess, sys

failures = []

def lines(path):
    with open(path, encoding="utf-8") as handle:
        return [json.loads(line) for line in handle if line.strip()]

def check(condition, message):
    if not condition:
        failures.append(message)
    else:
        print("mcp: ok — %s" % message)

offline = lines(os.environ["TRANSCRIPT"])
by_id = {}
for message in offline:
    if "id" in message and message["id"] is not None:
        by_id[message["id"]] = message

check(all(message.get("jsonrpc") == "2.0" for message in offline), "每条响应都是 jsonrpc 2.0 的一行 JSON")
requested = []
with open(os.environ["REQFILE"], encoding="utf-8") as handle:
    for line in handle:
        if not line.strip():
            continue
        try:
            requested.append(json.loads(line))
        except json.JSONDecodeError:
            requested.append(None)   # 畸形行也要计数，但它不该有 id
wanted = [item["id"] for item in requested
          if isinstance(item, dict) and item.get("id") is not None]
check(len(by_id) == len(wanted),
      "%d 行输入 → %d 条带 id 的响应（通知不回响应）" % (len(requested), len(by_id)))
check(sorted(by_id) == sorted(wanted), "带 id 的请求逐条有响应，不多不少")
check(sum(1 for message in offline if message.get("id") is None) == 1,
      "畸形 JSON 只回一条 id 为 null 的解析错误")
check(2 in by_id and by_id[2].get("result") == {}, "ping 回空 result")
check(1 in by_id, "initialize 有响应")
info = by_id.get(1, {}).get("result", {})
check(info.get("protocolVersion") == "2024-11-05", "initialize 回协议版本")
check(info.get("serverInfo", {}).get("name") == "compute-ring", "initialize 回服务名")
check("tools" in info.get("capabilities", {}), "initialize 声明 tools 能力")
check(isinstance(info.get("instructions"), str) and "只读" in info["instructions"],
      "instructions 说明这是只读服务")

tools = by_id.get(3, {}).get("result", {}).get("tools", [])
names = [tool["name"] for tool in tools]
check(names == ["get_status", "get_advice", "get_quota", "get_forecast", "get_video_compute", "get_usage_days", "export_usage"],
      "tools/list 恰好是那七个只读工具")
check(all(tool.get("inputSchema", {}).get("type") == "object" for tool in tools),
      "每个工具都给出 object 输入 schema")
check(all(tool["inputSchema"].get("additionalProperties") is False for tool in tools),
      "工具 schema 拒绝多余参数")
check(all(isinstance(tool.get("description"), str) and tool["description"] for tool in tools),
      "每个工具都有中文说明")

advice = by_id.get(4, {}).get("result", {})
check(advice.get("isError") is True, "应用未运行时 get_advice 是工具级错误，不是协议错误")
check(advice.get("content", [{}])[0].get("text") == "算力环未运行，请先打开应用",
      "错误文案可直接念给用户")
check("result" in by_id.get(5, {}) and "error" not in by_id.get(5, {}),
      "get_status 在未运行时同样返回 content 而不是协议 error")
check(by_id.get(7, {}).get("error", {}).get("code") == -32602, "days 越界返回 -32602")
check("必须是 1..730" in by_id.get(7, {}).get("error", {}).get("message", ""), "越界原因可操作")
check(by_id.get(8, {}).get("error", {}).get("code") == -32602, "format 非 json/csv 返回 -32602")
check(by_id.get(9, {}).get("error", {}).get("code") == -32602, "未知工具返回 -32602")
check(by_id.get(10, {}).get("error", {}).get("code") == -32601, "未知方法返回 -32601")
check("hint" in by_id.get(10, {}).get("error", {}).get("data", {}), "未知方法附可用方法提示")
check(6 not in by_id or "result" in by_id.get(6, {}) or "error" in by_id.get(6, {}),
      "days=7 要么成功要么明确报错，不得静默")
video_offline = by_id.get(13, {}).get("result", {})
check(video_offline.get("isError") is True, "应用未运行时 get_video_compute 是工具级错误")
check(video_offline.get("content", [{}])[0].get("text") == "算力环未运行，请先打开应用",
      "视频算力的离线错误同样可直接念给用户")
for offline_id in (11, 12):
    offline_export = by_id.get(offline_id, {}).get("result", {})
    check(offline_export.get("isError") is True, "应用未运行时 export_usage(%s) 是工具级错误" % offline_id)
    check(offline_export.get("content", [{}])[0].get("text") == "算力环未运行，请先打开应用",
          "未运行的导出工具也说清楚原因")

live_path = os.environ.get("LIVE")
if live_path:
    live = {message.get("id"): message for message in lines(live_path)}
    call = live.get(4, {}).get("result", {})
    check(call.get("isError") is False, "在线 get_advice 不是错误")
    text = call.get("content", [{}])[0].get("text", "")
    payload = json.loads(text)
    check(payload.get("schemaVersion") == 1, "在线 get_advice 带 schemaVersion")
    for key in ("ok", "generatedAt", "recommended", "headline", "detail", "levels", "headroom", "reason"):
        check(key in payload, "在线 get_advice 含字段 %s" % key)
    check(call.get("structuredContent") == payload, "structuredContent 与正文 JSON 一致")
    lowered = text.lower()
    for mark in ("authorization", "cookie", "api_key", "accesstoken", "/users/", "/volumes/"):
        check(mark not in lowered, "工具结果不含「%s」" % mark)
    days = live.get(6, {}).get("result", {})
    check(days.get("isError") is False, "days=7 在线成功")
    video = live.get(13, {}).get("result", {})
    check(video.get("isError") is False, "在线 get_video_compute 不是错误")
    video_text = video.get("content", [{}])[0].get("text", "")
    video_payload = json.loads(video_text)
    check(video_payload.get("readOnly") is True and video_payload.get("schemaVersion") == 2,
          "在线视频算力带只读标记与 schemaVersion 2")
    check([p.get("id") for p in video_payload.get("platforms", [])] == ["libtv", "xiaoyunque"],
          "在线视频算力固定 LibTV、小云雀两个平台")
    check(all("localBalance" not in p and "running" not in p for p in video_payload.get("platforms", [])),
          "视频算力结果不带已删除平台的 localBalance / running 字段")
    check(all(p.get("balance") is None or p["balance"].get("points") is None
              for p in video_payload.get("platforms", [])
              if p.get("state") in ("loading", "unconfigured", "failed")),
          "小云雀未登录或失败时不伪造积分数值")
    check(video.get("structuredContent") == video_payload, "视频算力 structuredContent 与正文 JSON 一致")
    video_lowered = video_text.lower()
    for mark in ("authorization", "cookie", "api_key", "accesstoken", "usertoken", "nickname",
                 "avatar", "uid=", "/users/", "/volumes/"):
        check(mark not in video_lowered, "视频算力结果不含「%s」" % mark)
    export = live.get(8, {})
    check("error" in export, "format=xml 在线同样被拒绝")
    for ident, fmt in ((11, "csv"), (12, "json")):
        result = live.get(ident, {}).get("result", {})
        check(result.get("isError") is False, "在线 export_usage %s 成功" % fmt)
        body = result.get("content", [{}])[0].get("text", "")
        cli = subprocess.run([os.environ["MCPBIN"], "--cli", "usage", fmt], capture_output=True)
        expected = json.loads(cli.stdout.decode("utf-8")).get("content", "")
        check(body.encode("utf-8") == expected.encode("utf-8"),
              "export_usage %s 正文与 CLI 逐字节一致（%d 字符，被截断就会在这里露馅）" % (fmt, len(expected)))
        if fmt == "csv":
            check(body.startswith("\ufeff") and body.endswith("\n"), "CSV 正文保留 UTF-8 BOM 与结尾换行")
        else:
            check(isinstance(json.loads(body).get("days"), dict), "JSON 正文是完整可解析的归档")

with open(os.environ["ERRLOG"], encoding="utf-8", errors="replace") as handle:
    log = handle.read()
check("ready" in log, "stderr 里有启动日志")
check("closed" in log, "stderr 里有 stdin 关闭日志")
check(all("jsonrpc" not in line for line in log.splitlines()), "日志绝不混进 stdout 协议流")
check(all(line.startswith("mcp: ") and not line.startswith("mcp: mcp:") for line in log.splitlines() if line.strip()),
      "stderr 日志只有一层 mcp: 前缀")

if failures:
    for failure in failures:
        print("mcp: FAIL %s" % failure)
    sys.exit(1)
print("mcp: PASS")
PY
