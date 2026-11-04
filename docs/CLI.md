# 本地 CLI

Grok Bot 的 `balances` 项增加 `nextResetAt`（服务器恢复时刻，Unix 秒或 null）、`resetObservation`（本机观测或 null）、`refreshIntervalSeconds`（300）、`extraResetProbability`（暂无可靠来源，为 null）。`lastSuccessAt` 与 `lastAttemptAt` 分别表示成功同步与最近尝试；时间到达本身不表示已经重置。

入口：项目中的 `scripts/energyctl`。控制已安装且正在运行的算力环；不启动第二个窗口，不修改账户数据，不开放 HTTP/TCP 端口。

```sh
./scripts/energyctl help
./scripts/energyctl status
./scripts/energyctl show radar
./scripts/energyctl show leaderboard
./scripts/energyctl show news
./scripts/energyctl show pricing
./scripts/energyctl show balance
./scripts/energyctl show compact
./scripts/energyctl focus start
./scripts/energyctl focus skip
./scripts/energyctl size 2
./scripts/energyctl move 800 500
./scripts/energyctl refresh
./scripts/energyctl hide
```

也可直接调用应用二进制：

```sh
"$HOME/Applications/算力环.app/Contents/MacOS/CodexPetEnergy" --cli status
```

## 命令约定

- `status` 只读，返回 JSON：`schemaVersion`、`version`（版本号，如 `1.5.0`）、`build`（构建号，未打包运行时为 `development`）、`buildDate`（构建日期 `yyyy-MM-dd`，未知为 null）、`mode`、`lastIntelMode`（情报页上次停留的子页）、`visible`、`sizeLevel`、`selectedAccount`、`autoHideInactiveAccounts`、`frame`、`countdownRowVisible`、`refreshing`、`nightWatch`、`radar`、`news`、`quota`、`balances`、`advice`。`nightWatch` 给出 `active`（AI 24小时待命是否开启）、`startedAt`（开启时间，Unix 秒；未开启为 null）、`autoStoppedAt` / `autoStopPercent`（最近一次因低电量自动关闭的时间与电量；手动开关会清除）、`notice`（低电量自动关闭提示，约十分钟后消失）。`news` 给出 `count`（当前条目数）、`checkedAt`（更新时间，Unix 秒）、`failures`（暂缺的来源名）。`version` / `build` / `buildDate` 与标题栏第三行、「更多 → 关于 算力环」显示的一致，可用于核对当前构建；完整版本记录见 [CHANGELOG.md](../CHANGELOG.md)。`balances` 每个账户（含 `codex`）给出 `id`、`title`、`state`（ok/loading/unconfigured/failed/stale）以及可用时的 `value`、`caption`、`detail`、`lastSuccessAt`、`lastAttemptAt`；`stale` 可携带上次成功值及状态说明；`hidden` 表示该账户当前是否被 Mini 条自动隐藏（总览页和 `advice` 仍覆盖全部账户）；`autoHideInactiveAccounts` 是 Mini 条「自动隐藏未打开应用的账户」开关的当前值。`advice` 给出本机规则计算的使用建议：`recommended`（账户 id，全部不可用时为 null）、`headline`、`detail`、`compact` 与逐账户 `levels`（充裕/偏紧/告急）。不输出账号令牌、Cookie、完整本地日志或项目路径。
- `show` 支持 `compact`、`quota`、`balance`、`projects`、`pricing`、`radar`、`leaderboard`、`news`，显示并切换现有窗口。`pricing` 打开省钱灯一级页；`radar`、`leaderboard`、`news` 打开「情报」页的对应子页。
- `focus start|pause|resume|skip|postpone|reset` 控制专注倒计时：开始、暂停、继续、跳过休息、推迟休息 5 分钟（每轮一次）、重置。只改计时状态，不改变界面尺寸；`status` 的 `focus` 给出 `phase`（idle/working/resting）、`paused`、`remainingSeconds`、`workMinutes`、`breakMinutes`、`completedRounds`、`postponesUsed`、`rowVisible`。时长与行开关只在「更多」菜单里改，CLI 不写偏好文件。
- `size 0..5` 设置界面大小并持久化：0 档最小（-10%），1 档标准，5 档最大（+32%）。
- `move X Y` 指定当前窗口左下角的屏幕逻辑点，原点是主屏左下角；坐标会限制在当前屏幕可见范围，并保存为后续 Mini 恢复位置。应读取返回的实际 `frame`，不能假定请求坐标一定被原样应用。
- `snapshot` 把当前浮窗按当前尺寸渲染为 PNG，写入 `~/Library/Caches/CodexPetEnergy/panel-snapshot.png`，返回 `snapshot` 路径；仅用于开发与样式检查。
- `refresh` 仅表示请求刷新当前页，不表示网络同步完成；来源仍有节流间隔。随后用 `status` 检查状态。
- `hide` 隐藏窗口，应用仍在运行；用 `show` 恢复。
- 成功时 `ok: true` 且退出码为 0；错误时返回 `ok: false`、`error`，退出码为 1。未启动应用时明确报错，不自动开启常驻进程。
- CLI 调整窗口尺寸与位置时直接应用，返回实际窗口尺寸；SwiftUI 内容更新由主线程随后完成。

## 给后续 AI 的操作顺序

先 `status` 保存当前 `mode`、`visible`、`sizeLevel` 和 `frame`，再调用需要的命令并回读。检查结束后按需要还原原尺寸、页面、坐标和可见性。使用此入口操作应用，无需模拟鼠标或直接改偏好文件。它控制现有 UI 设置；修改视觉样式、布局代码仍需编辑源码并构建。

通信使用同用户 Unix socket：`~/Library/Caches/CodexPetEnergy/control/app.sock`。目录权限 0700、socket 权限 0600，连接双方检查用户 ID，请求有大小与读写等待限制。服务随应用启动和退出，不创建独立后台任务。

## 倒计时布局

> 历史值（v1.5.9 之前，仅作旧记录）：Mini 宽度 320 pt；账户区每行 58 pt（3 列），上下共 6 pt 内边距；底部固定 82 pt，含建议行、雷达行（各 22 pt）与 AI 24小时待命行（38 pt）；省钱灯行与专注倒计时行各额外 22 pt；有效倒计时再增加 22 pt。

当前契约（v1.5.9 起）：Mini 宽度固定 296 pt；账户区每行 50 pt（3 列），最多 2 行共 6 个账户，第 7 个起只从总览查看，上下共 4 pt 内边距；底部固定 92 pt = 建议行 20 pt + 状态条 20 pt + 重置雷达行 20 pt + AI 24小时待命行 32 pt。专注、省钱灯、重置倒计时合并进同一条 20 pt 状态条，开关任一项只改变内容、不再改变窗口高度；状态条按实际显示项数降级：1 项保留完整文案，2 项图标 + 短文案，3 项只留 SF Symbol 图标。Mini 高度 = 50 × 账户行数（最多 2 行）+ 4 + 92 + 9。`countdownRowVisible` 可用于查询当前状态。账户被自动隐藏后由剩余账户均分同一行，窗口宽度不变。

AI 24小时待命行固定占 32 pt（历史版本为 38 pt），始终显示；为避免误触，Mini 行需在 3 秒内点击两次确认（第一次进入「确认开启 / 确认关闭」，状态文字与按钮同步显示 3→1 秒倒计时），「更多」菜单一次点击即切换。`status` 的 `nightWatch.active` 可核对状态。熄屏模式防电脑空闲睡眠，并调用 `/usr/bin/pmset displaysleepnow` 请求显示器休眠；不调暗亮度、不盖黑幕；唤醒后可能需要解锁，显示器后续何时再次休眠由系统设置决定。关闭/退出只释放防睡眠断言，不主动唤醒屏幕；使用电池且电量 ≤15% 时自动关闭，并在 Mini 条提示约十分钟。

重置雷达参考 Codex Resets（https://codex-resets.com/zh-CN）和 codex-reset.com（https://codex-reset.com/zh/）。有效第三方时间预告使 `radar.sourceAnnouncement` 为 true 并显示倒计时。兼容字段 `radar.officialConfirmed` 保留但为 false；时间预告不会自动生成 100% 概率。预告撤回、完成、来源过期或超过预告时刻 2 小时后清除。预测值仍按有效来源计算：一站有效用该站，两站有效且均为 24 小时窗口时等权平均，`radar.averaged` 为 true。不同窗口不平均。

`radar.codexResetsProbability` 和 `radar.codexResetProbability` 分别给出两站当前有效原值；缺失或过期为 null，不填零。两个 URL 字段保留来源归属。`radar.fresh` 仍表示 Codex Resets 状态新鲜；`radar.probabilityFresh` 表示当前选用数值有效，两者相互独立。请求失败可暂留新鲜缓存并列出错误，重试不延长来源有效期。

兼容性：原命令与页面原始标识（`quota`、`balance`、`projects`、`radar`、`compact`）保持不变；Mini 内部账户导航扩展不改变 CLI 的 `show` 参数。`refresh` 遵循当前页及所选账户的刷新范围。

## 熄屏与旧版亮度恢复

`energyctl night-watch on|off|restore` 分别请求开启、关闭待命和恢复旧版遗留的亮度。`nightWatch.displaySleepFailed` 为 true 表示系统熄屏命令执行失败；`active` 为 false 表示失败后已释放防睡眠断言。命令执行成功只代表系统接受请求，实际屏幕状态仍需现场确认。

新版不修改亮度；仅当旧版留有待恢复记录时，`nightWatch.pendingBrightnessRecovery` 与 `screens` 提供恢复线索，更多菜单会显示“恢复旧版屏幕亮度并退出待命”；全局快捷键 Control+Option+Command+R 仍可恢复。旧记录未能恢复时保留，避免把其他屏幕的亮度覆盖。

## 待命方式（v1.5.5）

“更多 → 待命方式”选择熄屏待命或可视待命，选择会保存。前者允许显示器休眠，后者阻止显示器空闲休眠；两者都防电脑空闲睡眠并保留低电量保护。切换到熄屏模式时立即请求系统显示器休眠；请求失败会保留此前方式并显示失败。

`energyctl night-watch mode-dark|mode-visible` 选择方式；`status` 中 `nightWatch.standbyMode` 返回 `dark` 或 `visible`。可视待命不会暂停其他 AI，也不检测 AI 任务是否活跃；会话锁屏仍可能阻断桌面操作。

待机命令状态增加 `nightWatch.displaySleepPending`（请求进行中）和 `nightWatch.displaySleepTimedOut`（最近请求超时）。熄屏请求在后台执行，默认 5 秒触发取消；底层系统启动或回收异常缓慢时，完整清理可能超过 5 秒。正常退出会保持事件循环，待所有子命令清理后退出；强制结束进程或断电不属于这一保证。
