# 本地 CLI

Grok Bot 的 `balances` 项增加 `nextResetAt`（服务器恢复时刻，Unix 秒或 null）、`resetObservation`（本机观测或 null）、`refreshIntervalSeconds`（300）、`extraResetProbability`（暂无可靠来源，为 null）。`lastSuccessAt` 与 `lastAttemptAt` 分别表示成功同步与最近尝试；时间到达本身不表示已经重置。

入口：项目中的 `scripts/energyctl`。控制已安装且正在运行的算力环；不启动第二个窗口，不修改账户数据。`energyctl` 本身只走 Unix socket，不开 HTTP/TCP 端口；只有显式执行 `energyctl api start` 才会在本机回环地址起一个只读 HTTP 服务，`energyctl mcp` 只在当前进程的标准输入输出上提供只读工具，两者都不常驻。

```sh
./scripts/energyctl help
./scripts/energyctl status
./scripts/energyctl advise
./scripts/energyctl quota
./scripts/energyctl forecast
./scripts/energyctl video
./scripts/energyctl days 7
./scripts/energyctl usage json
./scripts/energyctl show radar
./scripts/energyctl show leaderboard
./scripts/energyctl show news
./scripts/energyctl show pricing
./scripts/energyctl show balance
./scripts/energyctl show compact
./scripts/energyctl show trends
./scripts/energyctl show system
./scripts/energyctl export json
./scripts/energyctl export csv
./scripts/energyctl focus start
./scripts/energyctl focus skip
./scripts/energyctl size 2
./scripts/energyctl form rail
./scripts/energyctl move 800 500
./scripts/energyctl refresh
./scripts/energyctl hide
./scripts/energyctl api status
./scripts/energyctl mcp
```

也可直接调用应用二进制：

```sh
"$HOME/Applications/算力环.app/Contents/MacOS/CodexPetEnergy" --cli status
```

## 命令约定

- `status` 只读，返回 JSON：`schemaVersion`、`version`（版本号，如 `1.5.0`）、`build`（构建号，未打包运行时为 `development`）、`buildDate`（构建日期 `yyyy-MM-dd`，未知为 null）、`mode`、`form`（Mini 形态：`bar` 横条 / `rail` 贴边竖条）、`lastIntelMode`（情报页上次停留的子页）、`visible`、`sizeLevel`、`selectedAccount`、`autoHideInactiveAccounts`、`frame`、`countdownRowVisible`、`refreshing`、`nightWatch`、`radar`、`news`、`quota`、`balances`、`advice`、`videoCompute`。`nightWatch` 给出 `active`（AI 24小时待命是否开启）、`startedAt`（开启时间，Unix 秒；未开启为 null）、`autoStoppedAt` / `autoStopPercent`（最近一次因低电量自动关闭的时间与电量；手动开关会清除）、`notice`（低电量自动关闭提示，约十分钟后消失）。`news` 给出 `count`（当前条目数）、`checkedAt`（更新时间，Unix 秒）、`failures`（暂缺的来源名）。`version` / `build` / `buildDate` 与标题栏第三行、「更多 → 关于 算力环」显示的一致，可用于核对当前构建；完整版本记录见 [CHANGELOG.md](../CHANGELOG.md)。`balances` 每个账户（含 `codex`）给出 `id`、`title`、`state`（ok/loading/unconfigured/failed/stale）以及可用时的 `value`、`caption`、`detail`、`lastSuccessAt`、`lastAttemptAt`；`stale` 可携带上次成功值及状态说明；`hidden` 表示该账户当前是否被 Mini 条自动隐藏（总览页和 `advice` 仍覆盖全部账户）；`autoHideInactiveAccounts` 是 Mini 条「自动隐藏未打开应用的账户」开关的当前值。`advice` 给出本机规则计算的使用建议：`recommended`（账户 id，全部不可用时为 null）、`headline`、`detail`、`compact` 与逐账户 `levels`（充裕/偏紧/告急）。不输出账号令牌、Cookie、完整本地日志或项目路径。`insights` 给出本机用量归档与预测摘要：`generatedAt`（Unix 秒；尚无采样为 null）、`dayCount`（归档天数）、`todayTokens`（今日聚合 Token）、`forecastCount`（有预测的窗口数）、`beforeResetCount`（预测会在重置前耗尽的窗口数）、`headroom`（跨账户调度建议，含 `constrained` / `alternative` / `constrainedRemaining` / `alternativeRemaining` / `constrainedWindowKey` / `alternativeWindowKey` / `reason`；无建议为 null。只比较百分比窗口账户，余额与积分账户一律不参与，两个数值都取自触发建议的那个窗口）、`comparableAccountCount`（参与跨账户比较的百分比窗口账户数）、`recentAlerts`（`window` / `level` / `usedPercent`）、`advice`（与 `energyctl advise` 同源的精简版，去掉 `accounts` 明细；老字段一个未动）。预测与告警只由新鲜且成功的读数产生。
- `show` 支持 `compact`、`quota`、`balance`、`projects`、`trends`、`system`、`pricing`、`radar`、`leaderboard`、`news`，显示并切换现有窗口。`pricing` 打开省钱灯一级页；`trends` 打开「趋势」一级页（只读本机归档，不触发网络刷新）；`system` 打开「系统」一级页（v1.5.19 / 第 107 版起），显示并切换窗口后由页面自己每 2 秒读本机计数，**不请求任何外部来源，也不返回系统读数的 JSON**——系统读数只在界面上看，不进 CLI / HTTP / MCP 输出；`radar`、`leaderboard`、`news` 打开「情报」页的对应子页。
- `focus start|pause|resume|skip|postpone|reset` 控制专注倒计时：开始、暂停、继续、跳过休息、推迟休息 5 分钟（每轮一次）、重置。只改计时状态，不改变界面尺寸；`status` 的 `focus` 给出 `phase`（idle/working/resting）、`paused`、`remainingSeconds`、`workMinutes`、`breakMinutes`、`completedRounds`、`postponesUsed`、`rowVisible`。时长与行开关只在「更多」菜单里改，CLI 不写偏好文件。
- `size 0..5` 设置界面大小并持久化：0 档最小（-10%），1 档标准，5 档最大（+32%）。
- `form bar|rail` 切换 Mini 形态：`bar` 为现有横条（尺寸、位置完全不变），`rail` 为贴边竖条（宽 168 pt，每账户一行 26 pt，高度 = 9 + 26 × 行数 + 20 优惠行 + 20 状态行）；低于 30% 或读取失败 / 未配置的账户标红置顶，组内按百分比升序。形态仍属于 `compact`，不改变 `mode`；切换会立即重算窗口尺寸与位置并持久化。竖条使用独立位置键（`energy-rail-edge`、`energy-rail-top-y`、`energy-rail-x`），拖动到距屏幕左右边缘 24 pt 内会吸附贴边。
- `move X Y` 指定当前窗口左下角的屏幕逻辑点，原点是主屏左下角；坐标会限制在当前屏幕可见范围，并保存为后续 Mini 恢复位置。应读取返回的实际 `frame`，不能假定请求坐标一定被原样应用。
- `snapshot` 把当前浮窗按当前尺寸渲染为 PNG，写入 `~/Library/Caches/CodexPetEnergy/panel-snapshot.png`，返回 `snapshot` 路径；仅用于开发与样式检查。
- `export json|csv` 把本机每日用量归档写到 `~/Library/Application Support/CodexPetEnergy/usage-export.json` 或 `.csv`，返回 `exportPath` 与 `exportFormat`；只含聚合 Token 与采样时刻，不含凭据、会话正文或项目路径。不指定路径、不上传、不自动定时执行；写盘失败（如自检环境）返回 `ok: false`。CSV 带 BOM 与 CRLF，并对 `=+-@` 开头的单元格做公式注入防护。
- `refresh` 仅表示请求刷新当前页，不表示网络同步完成；来源仍有节流间隔。随后用 `status` 检查状态。
- `hide` 隐藏窗口，应用仍在运行；用 `show` 恢复。
- 成功时 `ok: true` 且退出码为 0；错误时返回 `ok: false`、`error`，退出码为 1。未启动应用时明确报错，不自动开启常驻进程。
- CLI 调整窗口尺寸与位置时直接应用，返回实际窗口尺寸；SwiftUI 内容更新由主线程随后完成。

## 只读数据命令（advise / quota / forecast / video / days / usage）

这五条命令与下面的 HTTP API、MCP 工具共用同一份响应构造器（`ReadOnlyPayloads`），字段完全同源，不存在「面板显示 A、脚本读到 B」。全部只读：不写文件、不发网络请求、不改应用状态，因此可以随时调用、可以并发调用。所有响应都带 `ok: true`、`schemaVersion: 1`、`generatedAt`（归档生成时刻，Unix 秒；尚无采样为 null）。自由文本字段统一截断到 200 字符并做脱敏，本机路径与凭据形状的内容一律以占位符替换。

- `advise`：调度建议。`recommended`（推荐账户 id，无可推荐时为 null）、`headline`、`detail`、`levels`（逐账户「充裕/偏紧/告急」）、`headroom`（跨账户切换建议，含触发窗口 key 与两侧余量；无建议为 null）、`constraint`（当前瓶颈窗口，含 `allowsCrossAccountSwitch`）、`waitHint`（短时窗口的「等重置」提示，不含切换建议）、`accounts`（逐账户明细）、`reason`（`ok` / `no-readings` / `readings-unavailable` / `readings-stale` / `no-recommendation`，机器可读，用来解释为什么没有推荐）。`headline` 说的「建议改用 X」与 `levels`、`headroom` 严格一致：备选账户本身不是「充裕」就不会输出切换文案。
- `quota`：额度语义。`accountCount`、`comparableAccountCount`（参与跨账户比较的百分比窗口账户数）、`accounts[]`。每个账户带 `state`、`value`（原样文案，如 `¥18.37` / `1,661`）、`metric`（`window` / `balance` / `points` / `unavailable`）与 `crossAccountComparable`（只有百分比窗口为 true）。`window` 账户给 `windows[]`（含 `windowLengthSeconds`、`windowLengthText`、`resetAt`、`forecast`）；`balance` 账户给 `balance`（`amount`、`currency`、`dailyBurn`、`runwayDays`、`sampleCount`、`text`；样本不足时 `dailyBurn`/`runwayDays` 为 null 并给 `unavailableReason`，绝不由余额换算出百分比）；`points` 账户给 `points`（`amount`、`valueText`、`cycleText`）；`unavailable` 账户给 `unavailableReason`/`unavailableText`，不会渲染成「已用 0%」。
- `forecast`：逐窗口耗尽预测与节奏。`beforeResetCount`、`windows[]`（`windowKey`、`title`、`windowLengthSeconds`/`windowLengthText` 按真实窗口长度给出，5 小时与 7 天窗口不再混用、`usedPercent`/`remainingPercent`、`resetAt`、`forecast`（`beforeReset` / `afterReset` / `unknown` + 原因）、`pace`（`label`、`elapsedPercent`、`delta`、窗口长度））。失败、未配置、已过期的读数不产生预测。
- `video`：视频算力。`readOnly: true`、`schemaVersion: 2`，`platforms[]` 固定 LibTV、小云雀、新片场 AIGC 三项，与编程账户余额、切换建议和 Mini 布局完全分离，也不进入 `creditsIDs`。每个平台给 `state`（loading/ok/unconfigured/failed/stale）、`plan`（读到才有，如至尊版VIP）、`balance`（`points` 可用积分、`memberPoints`、`bonusPoints`、`expiresAt` / `nextResetAt` Unix 秒、`expiresText`、`nextUpdateAt`、`updateText`、`updateCountdownText`、`updateIsEstimated`）、`quotes[]`（`id`、`modelID`、`title`、`resolution`、`pointsPerSecond`、`sampleDurationSeconds`、`sampleCost`、`minutesRemaining`、`minutesText`，失败行另带 `error`）与 `note`。LibTV 按官方 5 秒样本试算接口折算（`sampleDurationSeconds: 5`、`sampleCost` 为样本消耗、`nextUpdateAt` 取官方 `nextResetTime` 且 `updateIsEstimated: false`），试算只报价，**不扣积分、不提交生成任务**；小云雀读官方只读的积分余额与每秒价目（`sampleDurationSeconds: 1`、`sampleCost` 恒为 null），下次更新按近两笔订阅发放 +1 自然月推断，`updateIsEstimated: true`；新片场 AIGC 只在本机执行 `shotlab credits balance --json`，`balance.points` 是创作币余额、`plan` 是空间名，`quotes` 为空且没有到期 / 更新日期。未登录时 `state: unconfigured`，不给积分、分钟数或日期；单个组合读取失败只在该行标原因（LibTV「试算失败」、小云雀「价目读取失败」），不影响其它行与整个平台。输出不含 Cookie、token、uid、昵称、头像、邮箱与本机绝对路径。
- `days [1..730]`：每日归档聚合，默认 30 天。命令行与 socket 两侧都严格校验 1..730，越界或非整数直接拒绝；构造响应时再夹紧一次，保证任何传输层进来的值都落在保留期内。返回 `requestedDays`、`dayCount`、`pricingRevision`、`series[]`（`date`、`totalTokens`、`totalTurns`、`sources`、`models`、`totalCostUSD`、`hasUnpriced`、`observations[]`）。只有聚合数字，没有项目路径与会话正文。
- `usage json|csv`：把归档正文直接输出到响应里（`format`、`contentType`、`content`），不写文件；写文件仍用 `export json|csv`。这份正文在 HTTP `/export/*` 与 MCP `export_usage` 里都是**完整原文、逐字节一致**：展示用字段有 200 字截断，导出正文没有（截一段会让 JSON 不合法、CSV 丢行）。CSV 的 UTF-8 BOM 由传输层按格式补回——JSON 字符串里的开头 BOM 会被解析器当空白吃掉，所以不靠响应里的文本带它。
- 参数校验与 `export` 一样严格：`advise`/`quota`/`forecast`/`video` 不接受额外参数，`days` 只接受 1..730 的整数，`usage` 只接受 `json`/`csv`；不合法输入退出码 1 并返回 `ok: false`。

## 本地只读 HTTP API（energyctl api）

`energyctl api start|stop|status` 管理一个只读的本机 HTTP 桥：它把上面这些只读命令原样暴露成 GET 端点，数据仍然来自正在运行的算力环，不新增任何数据来源。

- 默认关闭；不创建 launchd、不做后台常驻、不随应用启动。`api start` 起一个独立进程，`api stop` 关掉它；算力环退出后，桥读到的是 503，不会替应用「活下来」。
- 只绑定 `127.0.0.1:19849`（避开 ClaudeBar 的 19848），绝不监听 `0.0.0.0` 或 IPv6 通配地址；`CODEX_PET_ENERGY_API_PORT`、`CODEX_PET_ENERGY_API_DIR` 仅供测试与开发改端口和状态目录。
- 只接受 `GET` 与 `HEAD`；其它方法返回 405 并带 `Allow: GET, HEAD`。未知路径 404，`days` 非法值 400。
- 算力环未运行时所有数据端点（含 `/health`）返回 503：`/health` 里 `appRunning: false`、`apiListening: true` 并带 `error` 说明，数据端点带 `command` 与「算力环未运行，请先打开应用」。API 不提供任何本地猜测值。
- `energyctl api status` 的 `appRunning` 只说它探得到的事：桥在监听时给 `true` / `false`（是否能在控制 socket 上问到应用），桥没起来时给 `null`（未知），不会因为「API 没开」就报成「算力环没运行」。`/health` 的 `version` / `build` / `buildDate` 与 `/status`、`energyctl status` 同格式（`buildDate` 为 `yyyy-MM-dd`，未知为 null）。
- pid 与状态文件写在 `~/Library/Caches/CodexPetEnergy/api/`（`api.pid`、`api.json`，权限 0600），`api stop` 与进程退出时清理；状态文件被外部删除时桥进程自行退出，不留孤儿监听。
- 端点与字段见 [docs/API.md](API.md)。响应不含 token、Cookie、API key、项目路径、会话正文。

## MCP（energyctl mcp）

`energyctl mcp`（等价于 `CodexPetEnergy --mcp`）在标准输入输出上提供一个 JSON-RPC 只读 MCP 服务：stdout 只走协议消息，日志一律写 stderr。支持 `initialize`、`ping`、`tools/list`、`tools/call`；只暴露 `get_status`、`get_advice`、`get_quota`、`get_forecast`、`get_video_compute`、`get_usage_days`、`export_usage` 七个只读工具，没有任何改状态的工具，也没有 `resources/list` 之外的数据出口。算力环未运行时工具返回错误并说明「算力环未运行，请先打开应用」。配置示例与工具表见 [docs/API.md](API.md)。

## 给后续 AI 的操作顺序

先 `status` 保存当前 `mode`、`visible`、`sizeLevel` 和 `frame`，再调用需要的命令并回读。检查结束后按需要还原原尺寸、页面、坐标和可见性。使用此入口操作应用，无需模拟鼠标或直接改偏好文件。它控制现有 UI 设置；修改视觉样式、布局代码仍需编辑源码并构建。

通信使用同用户 Unix socket：`~/Library/Caches/CodexPetEnergy/control/app.sock`。目录权限 0700、socket 权限 0600，连接双方检查用户 ID，请求有大小与读写等待限制。服务随应用启动和退出，不创建独立后台任务。

## 倒计时布局

> 历史值（v1.5.9 之前，仅作旧记录）：Mini 宽度 320 pt；账户区每行 58 pt（3 列），上下共 6 pt 内边距；底部固定 82 pt，含建议行、雷达行（各 22 pt）与 AI 24小时待命行（38 pt）；省钱灯行与专注倒计时行各额外 22 pt；有效倒计时再增加 22 pt。

当前契约（v1.5.10 起）：Mini 宽度固定 296 pt；账户区每行 50 pt（3 列），最多 4 行共 12 格，随可见账户数增行，第 13 个起只从总览查看，上下共 4 pt 内边距；底部固定 92 pt = 建议行 20 pt + 状态条 20 pt + 重置雷达行 20 pt + AI 24小时待命行 32 pt。专注、省钱灯、重置倒计时合并进同一条 20 pt 状态条，开关任一项只改变内容、不再改变窗口高度；状态条按实际显示项数降级：1 项保留完整文案，2 项图标 + 短文案，3 项只留 SF Symbol 图标。Mini 高度 = 50 × 账户行数（最多 4 行）+ 4 + 92 + 9。`countdownRowVisible` 可用于查询当前状态。账户被自动隐藏后由剩余账户均分同一行，窗口宽度不变。

AI 24小时待命行固定占 32 pt（历史版本为 38 pt），始终显示；为避免误触，Mini 行需在 3 秒内点击两次确认（第一次进入「确认开启 / 确认关闭」，状态文字与按钮同步显示 3→1 秒倒计时），「更多」菜单一次点击即切换。`status` 的 `nightWatch.active` 可核对状态。熄屏模式防电脑空闲睡眠，并调用 `/usr/bin/pmset displaysleepnow` 请求显示器休眠；不调暗亮度、不盖黑幕；唤醒后可能需要解锁，显示器后续何时再次休眠由系统设置决定。关闭/退出只释放防睡眠断言，不主动唤醒屏幕；使用电池且电量 ≤15% 时自动关闭，并在 Mini 条提示约十分钟。

重置雷达参考 Codex Resets（https://codex-resets.com/zh-CN）和 codex-reset.com（https://codex-reset.com/zh/）。有效第三方时间预告使 `radar.sourceAnnouncement` 为 true 并显示倒计时。兼容字段 `radar.officialConfirmed` 保留但为 false；时间预告不会自动生成 100% 概率。预告撤回、完成、来源过期或超过预告时刻 2 小时后清除。预测值仍按有效来源计算：一站有效用该站，两站有效且均为 24 小时窗口时等权平均，`radar.averaged` 为 true。不同窗口不平均。

`radar.codexResetsProbability` 和 `radar.codexResetProbability` 分别给出两站当前有效原值；缺失或过期为 null，不填零。两个 URL 字段保留来源归属。`radar.fresh` 仍表示 Codex Resets 状态新鲜；`radar.probabilityFresh` 表示当前选用数值有效，两者相互独立。请求失败可暂留新鲜缓存并列出错误，重试不延长来源有效期。

兼容性：原命令与页面原始标识（`quota`、`balance`、`projects`、`radar`、`compact`）保持不变；Mini 内部账户导航扩展不改变 CLI 的 `show` 参数。`show` 的参数表在 v1.5.19 只新增 `system` 一个取值，旧取值的行为一字未改，脚本遇到不认识的页面名仍会收到「无效页面」错误与完整用法串。`refresh` 遵循当前页及所选账户的刷新范围；`show trends` 与 `refresh` 在趋势页都只读本机归档，不请求任何外部来源；`refresh` 在系统页只重启本机采样，不顺带请求视频算力。`export` 是新增的只写本机命令，不开放端口、不上传数据；趋势页按钮与 CLI 写的是同一个目录与文件名。

## 熄屏与旧版亮度恢复

`energyctl night-watch on|off|restore` 分别请求开启、关闭待命和恢复旧版遗留的亮度。`nightWatch.displaySleepFailed` 为 true 表示系统熄屏命令执行失败；`active` 为 false 表示失败后已释放防睡眠断言。命令执行成功只代表系统接受请求，实际屏幕状态仍需现场确认。

新版不修改亮度；仅当旧版留有待恢复记录时，`nightWatch.pendingBrightnessRecovery` 与 `screens` 提供恢复线索，更多菜单会显示“恢复旧版屏幕亮度并退出待命”；全局快捷键 Control+Option+Command+R 仍可恢复。旧记录未能恢复时保留，避免把其他屏幕的亮度覆盖。

## 待命方式（v1.5.5）

“更多 → 待命方式”选择熄屏待命或可视待命，选择会保存。前者允许显示器休眠，后者阻止显示器空闲休眠；两者都防电脑空闲睡眠并保留低电量保护。切换到熄屏模式时立即请求系统显示器休眠；请求失败会保留此前方式并显示失败。

`energyctl night-watch mode-dark|mode-visible` 选择方式；`status` 中 `nightWatch.standbyMode` 返回 `dark` 或 `visible`。可视待命不会暂停其他 AI，也不检测 AI 任务是否活跃；会话锁屏仍可能阻断桌面操作。

待机命令状态增加 `nightWatch.displaySleepPending`（请求进行中）和 `nightWatch.displaySleepTimedOut`（最近请求超时）。熄屏请求在后台执行，默认 5 秒触发取消；底层系统启动或回收异常缓慢时，完整清理可能超过 5 秒。正常退出会保持事件循环，待所有子命令清理后退出；强制结束进程或断电不属于这一保证。
