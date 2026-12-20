# 本地只读接口（HTTP API 与 MCP）

算力环给本机脚本和其它 AI 工具提供三条**只读**通道：终端 CLI（`energyctl`）、本地 HTTP API（`energyctl api`）、MCP stdio（`energyctl mcp`）。三条通道的响应由同一个构造器（`ReadOnlyPayloads`）生成，字段完全同源——面板、终端、HTTP、MCP 读到的「剩多少、什么时候重置、该不该换账户」是同一个数。

本文只讲 HTTP API 与 MCP；CLI 命令约定见 [CLI.md](CLI.md)，数据与隐私边界见 [隐私与数据.md](隐私与数据.md)。

## 一、共同边界

- **只读**：没有任何端点或工具能改状态。`hide` / `show` / `refresh` / `move` / `size` / `form` / `focus` / `night-watch` / `export` 都不在 HTTP 路由表和 MCP 工具表里，回归测试（`ReadOnlyTransportSelfTest`、`scripts/test-api.sh`、`scripts/test-mcp.sh`）会盯住这两张表不扩大。
- **只在本机**：HTTP 只绑定 `127.0.0.1:19849`（避开 ClaudeBar 的 19848），地址写死在代码里，不读配置、不接参数，不可能绑到 `0.0.0.0` 或 IPv6 通配地址。MCP 走标准输入输出，**完全不开端口**。
- **默认关闭、不常驻**：`api` 服务不随应用启动，也不注册 launchd。只有你显式执行 `energyctl api start` 才有一个独立进程在监听，`api stop` 即关闭。MCP 进程由 AI 客户端拉起，客户端关掉它就退出。
- **数据来自正在运行的算力环**：接口自己不抓网络、不读凭据文件。算力环没开着就返回 503 / 工具报错，绝不给本地猜测值。
- **不带敏感信息**：响应不含 token、Cookie、API key、项目路径、会话正文。整份响应出网关前递归过脱敏（本机路径 → `[已脱敏路径]`，凭据形状的内容 → `[已脱敏]`，`token`/`api_key`/`cookie`/`authorization` 等字段名直接丢弃，自由文本截断到 200 字符；导出正文只脱敏、不截断，见下表 `/export/*`）。

## 二、HTTP API

### 开关与状态

```sh
./scripts/energyctl api start     # 起一个只监听 127.0.0.1 的只读桥，返回 pid / port / baseUrl
./scripts/energyctl api status    # 是否在监听、端口、端点表、状态文件位置；桥没起来时 appRunning 是 null
./scripts/energyctl api stop      # 停止并清理 pid / 状态文件
```

- pid 与状态文件写在 `~/Library/Caches/CodexPetEnergy/api/`（`api.pid`、`api.json`），权限 0600；`api stop`、进程正常退出时清理。状态文件被外部删除（例如调用方的临时目录被回收）时桥进程自查后主动退出，不留孤儿监听。
- `api status` 的 `appRunning` 只回答「问到的是什么」：桥在监听时给 `true` / `false`，桥没起来时给 `null`（未知）。**API 没开不等于算力环没运行**；要判断应用在不在跑，看桥在监听时的 `/health`，或直接看控制 socket。
- `CODEX_PET_ENERGY_API_PORT` / `CODEX_PET_ENERGY_API_DIR` 只给测试与开发用（回归脚本用随机空闲端口，避免撞上正在使用的实例）。
- 只接受 `GET` 与 `HEAD`；`POST` / `PUT` / `DELETE` / `PATCH` 一律 **405** 并带 `Allow: GET, HEAD`。未知路径 **404**，参数非法 **400**。

### 端点

所有 JSON 响应都带 `ok`、`schemaVersion: 1`。

| 端点 | 内容 | 对应 CLI |
| --- | --- | --- |
| `GET /health` | `version`、`build`、`buildDate`（`yyyy-MM-dd` 文本，与 `/status`、`energyctl status` 同格式；取不到为 null，未打包时 `version`/`build` 为 `development`）、`appRunning`、`apiListening`、`address`、`port`、`uptimeSeconds`、`readOnly`；算力环未运行时 `error`，状态码 503。桥正常是这份 App 自己起的子进程，三处版本一致；用别的构建手动起桥时，`/health` 说的是起桥那一份构建 | — |
| `GET /status` | 应用完整状态：`mode`、`form`、`visible`、`frame`、`balances`、`radar`、`news`、`focus`、`nightWatch`、`insights`（含 `advice`/`headroom`/`comparableAccountCount`/`recentAlerts`）、`videoCompute`（只放精简摘要） | `status` |
| `GET /advice` | `recommended`、`headline`、`detail`、`levels`、`headroom`、`constraint`、`waitHint`、`accounts`、`reason` | `advise` |
| `GET /quota` | `accountCount`、`comparableAccountCount`、`accounts[]`（`metric` = `window`/`balance`/`points`/`unavailable`、`crossAccountComparable`、逐类型明细） | `quota` |
| `GET /forecast` | `beforeResetCount`、`windows[]`（`windowKey`、真实 `windowLengthSeconds`、`usedPercent`、`resetAt`、`forecast`、`pace`） | `forecast` |
| `GET /video` | 视频算力：`readOnly`、`schemaVersion: 2`、`platforms[]`（固定 `libtv`、`xiaoyunque`、`xinpianchang` 三项，各给 `state`/`plan`（读到才有）/`balance`/`quotes[]`/`note`；小云雀未登录或 Shotlab CLI 不可用即 `unconfigured`，不给积分或分钟数，也不带任何账户字段） | `video` |
| `GET /usage/days?days=30` | `requestedDays`、`dayCount`、`pricingRevision`、`series[]`；`days` 取 1..730，省略默认 30，非整数或越界返回 400 | `days` |
| `GET /export/usage.json` | 归档正文本体（`Content-Type: application/json; charset=utf-8`），不套 JSON 信封、不写文件；与 `energyctl usage json` **逐字节一致，不截断** | `usage json` |
| `GET /export/usage.csv` | 归档正文本体（`text/csv; charset=utf-8`，带 UTF-8 BOM 与 CRLF），与 `energyctl usage csv` **逐字节一致，不截断** | `usage csv` |

额度语义的四类账户在 API 里互不换算，这是最常见的误读点：

- `window`：百分比窗口账户（如 Codex、Gemini），带 `windows[]`，只有这类账户 `crossAccountComparable: true`，才可能出现在 `headroom` 里。
- `balance`：现金余额账户（DeepSeek）。`amount` + `currency`，消耗样本足够时给 `dailyBurn`/`runwayDays`，样本不足时这两个是 **null** 并带 `unavailableReason`，`text` 写成「无法估算」。**余额永远不会被读成「剩 100%」。**
- `points`：积分池账户（Qoder、Trae、WorkBuddy 等）。只给 `amount`/`valueText`/`cycleText`，不参与调度。
- `unavailable`：读取失败 / 未配置 / 已过期。给原因，不给 0%；不产生预测、不参与建议、不触发告警。

视频算力（`/video`）是独立的只读数据面：LibTV、小云雀与新片场 AIGC 都不进入 `balances`、`creditsIDs`、`headroom` 或 Mini 布局，也不参与「该不该换账户」的判断。

- LibTV：`balance` 给 `points` / `memberPoints` / `bonusPoints` / `expiresAt` / `nextResetAt`，`quotes[]` 按模型和规格列出 5 秒样本试算结果，有效报价的 `quotedAt` 为本次取价时间，`sampleDurationSeconds` 恒为 5，`sampleCost` 是样本总消耗；`nextUpdateAt` 直接取官方 `nextResetTime`，`updateIsEstimated: false`。分钟数由官方试算接口的实时倍率折算，不写死价格；试算只报价，**不扣积分、不提交生成任务**。
- 小云雀：登录态来自本机小云雀客户端的 Cookie 库，只读复制副本查询 `host_key` 命中 `jianying.com` 的 `name` / `value` 两列，原库不写回、副本用完即删，请求会话 ephemeral 不落盘。`balance.points` = `vip_credit + gift_credit + purchase_credit`；`quotes[]` 是官方价目接口的每秒积分单价，有效报价携带独立于余额的 `quotedAt`，`sampleDurationSeconds` 恒为 1、`sampleCost` 恒为 `null`（接口没有样本概念）。下次更新没有官方字段，由最近两笔「订阅积分」发放记录 +1 自然月推断，因此 `updateIsEstimated: true`，读端必须按「预计更新」转述。
- 新片场 AIGC：只在本机执行 `shotlab credits balance --json`（官方 CLI），`balance.points` 取 `balance_atomic / 10^decimal_places`（缺原子数时退回 `display_amount`），`plan` 是空间名（如「个人空间」）；`quotes[]` 为空，CLI 不提供到期 / 更新日期时这两个字段是 `null`，不猜。CLI 未安装或未登录是 `state: "unconfigured"`；应用不读取、不转发其登录令牌。
- 缺字段一律是 `null`，缺失只给 `message` / `error` 原因，绝不补 0：未登录是 `state: "unconfigured"`，读取失败是 `failed`，两条路径都不带积分数值。单个价目或试算失败只在该行标原因（LibTV「试算失败」、小云雀「价目读取失败」），不影响其它行与整个平台。
- 查询都只是只读请求，不调用生成、购买、领取、加速或付费下载；输出中不含 Cookie、token、uid、昵称、头像、邮箱与本机绝对路径，错误文案同样。

`/advice` 的 `reason` 是机器可读字段：`ok` / `no-readings`（还没采过样）/ `readings-unavailable`（全部失败或未配置）/ `readings-stale`（读数都过期了）/ `no-recommendation`（有可用数据但没有该切的账户）。

### 验证

```sh
curl -s http://127.0.0.1:19849/health | python3 -m json.tool
curl -s http://127.0.0.1:19849/advice  | python3 -c 'import json,sys; d=json.load(sys.stdin); print(d["reason"], d["recommended"])'
curl -s http://127.0.0.1:19849/video   | python3 -c 'import json,sys; d=json.load(sys.stdin); print([(p["id"], p["state"]) for p in d["platforms"]])'
curl -s -o /dev/null -w '%{http_code}\n' -X POST http://127.0.0.1:19849/status   # 405
lsof -nP -iTCP:19849 -sTCP:LISTEN                                                  # 只应看到 127.0.0.1:19849
```

端到端回归（503 / 405 + Allow / 404 / 400 / 恶意请求行 / 监听地址 / 文件权限 / 孤儿自愈 / stop 清理 / 与 CLI 同源比对）：

```sh
zsh scripts/test-api.sh
```

## 三、MCP（stdio）

```sh
./scripts/energyctl mcp            # 等价于 CodexPetEnergy --mcp
```

JSON-RPC 2.0 走 stdin/stdout，一行一条消息；**stdout 只有协议消息，日志一律写 stderr**。支持 `initialize`、`ping`、`tools/list`、`tools/call`；`notifications/*` 直接吞掉不回复。协议版本 `2024-11-05`，serverInfo 为 `compute-ring` / 算力环。

| 工具 | 参数 | 返回 |
| --- | --- | --- |
| `get_status` | 无 | 应用完整状态 |
| `get_advice` | 无 | 与 `/advice` 同源 |
| `get_quota` | 无 | 与 `/quota` 同源 |
| `get_forecast` | 无 | 与 `/forecast` 同源 |
| `get_video_compute` | 无 | 与 `/video` 同源 |
| `get_usage_days` | `days`（可选，1..730，默认 30） | 与 `/usage/days` 同源 |
| `export_usage` | `format`（可选，`json`/`csv`，默认 `json`） | 归档正文文本，**不写文件** |

每个工具都返回 `content: [{ "type": "text", "text": "<JSON>" }]`，能解析为对象时另带 `structuredContent`，便于客户端直接读字段。参数越界/非法返回 `-32602`，未知方法返回 `-32601` 并带 `data.hint`；算力环未运行时工具结果是 `isError: true`，正文写明「算力环未运行，请先打开应用」。

`tools/list` 里每个工具的 `inputSchema` 都是 `type: object` 且 `additionalProperties: false`——客户端传多余参数会被拒绝，不会被静默忽略。

### 配置示例

只读、本机、不需要网络端口：MCP 模式由客户端按需拉起一个进程，通过管道通信。

Codex（`~/.codex/config.toml`）：

```toml
[mcp_servers.compute-ring]
command = "/Users/<你>/Applications/算力环.app/Contents/MacOS/CodexPetEnergy"
args = ["--mcp"]
```

Qoder / 其它按 `mcp.json` 的客户端：

```json
{
  "mcpServers": {
    "compute-ring": {
      "command": "/Users/<你>/Applications/算力环.app/Contents/MacOS/CodexPetEnergy",
      "args": ["--mcp"]
    }
  }
}
```

也可以直接指向仓库脚本（开发时）：`"command": "<仓库路径>/scripts/energyctl", "args": ["mcp"]`。

先手工验证握手与工具表：

```sh
printf '%s\n' '{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2024-11-05","capabilities":{},"clientInfo":{"name":"probe","version":"0"}}}' \
  '{"jsonrpc":"2.0","method":"notifications/initialized"}' \
  '{"jsonrpc":"2.0","id":2,"method":"tools/list"}' \
  '{"jsonrpc":"2.0","id":3,"method":"tools/call","params":{"name":"get_advice","arguments":{}}}' \
  | "$HOME/Applications/算力环.app/Contents/MacOS/CodexPetEnergy" --mcp
```

```sh
zsh scripts/test-mcp.sh
```

## 四、给 AI 客户端的用法建议

1. 先 `get_advice`（或 `GET /advice`）拿结论，再用 `get_quota` / `get_forecast` 看它引用的具体窗口；`reason` 字段告诉你能不能据此做决定。
2. 把「余额」和「积分」当作不可比的信息：只有 `crossAccountComparable: true` 的账户才参与「建议改用 X」；短时窗口（如 5 小时）耗尽只会给「等重置」提示（`waitHint`、`constraint.allowsCrossAccountSwitch == false`），不是换账户的信号。
3. 数据是采样快照，不是实时流。看 `generatedAt` 和各账户的 `fresh`，`false` 时先去开算力环刷一次，再回来读。
4. 视频算力是独立模块：查 LibTV、小云雀与新片场 AIGC 的积分、可生成分钟数与更新倒计时用 `get_video_compute`（或 `GET /video`、`energyctl video`）。健康检查用 `energyctl video --check`：只读输出每平台 `state`、`message`、`lastSuccessAt` 与积分，任一平台不是 `ok` 时退出码为 1。小云雀的 `updateIsEstimated: true` 表示「按近两月发放推断」的预计日期，转述时要写「预计更新」；新片场只有从 Shotlab CLI 读到的创作币余额与空间名，没有到期 / 更新日期；`unconfigured` / `failed` 时按原样转述原因，不要自己补余额或分钟数。
5. 接口不提供任何写操作。要改窗口、尺寸、待命、专注计时，用 `energyctl` 的对应命令，或在应用里操作。
