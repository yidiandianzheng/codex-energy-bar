# 更新日志

## 未发布（2026-11-03）· 专注倒计时 + Mini 条排版瘦身（v1.5.9 · 第 96 版）

- 新增 `Sources/CodexPetEnergy/WorkSession.swift`：专注倒计时状态机（纯 Foundation，不依赖 SwiftUI/AppKit）。默认工作 45 分钟、休息 5 分钟，休息结束自动进入下一轮；支持暂停/继续/跳过休息/推迟 5 分钟（每轮一次）/重置；倒计时按绝对时刻计算，睡眠或退出后回来迟到超过 120 秒只切换状态、不响铃；状态写入 `UserDefaults`（`energy-focus-session`），重启后接着上一轮，到点已久的一轮直接作废。
- 新增 `WorkSessionController.swift`：1 秒心跳（仅在运行中启动）、到点播放校园铃声、窗口唤醒时立即补算一次；声音与休息卡片可注入关闭，供离线回归使用。
- 新增 `SchoolBell.swift`：现场合成两段校园铃声，不依赖外部音频文件——工作结束播「下课铃」（铁钟敲三下，0 / 0.84 / 1.68 秒），休息结束播「上课铃」（同一口钟敲五下，0 / 0.84 / 1.68 / 2.52 / 3.36 秒）。每一下由 1×（268 Hz）、2.76×、5.40×、8.93× 四个非谐分音按不同速度衰减叠成金属余音，外加一记 4 ms 的白噪声锤击；44.1 kHz / 16 bit 单声道 WAV 写入 `~/Library/Caches/CodexPetEnergy/` 后复用，尾部 0.25 秒淡出避免硬切。合成失败退回系统提示音。
- 新增 `BreakReminderPanel.swift`：屏幕上方居中的置顶休息卡片（不抢焦点、可拖动），显示「该休息了」、本轮专注时长、休息倒计时，可直接跳过或推迟 5 分钟；休息结束或跳过后自动收起。
- 新增 Mini 条专注行 `CompactFocusButton.swift`：未开始 / 专注中 / 已暂停 / 休息中四种状态，整行点击即开始、暂停、继续、跳过；秒数由 `TimelineView` 驱动，不额外发布每秒状态。行高 22 pt，默认显示，`EnergyPanelLayout` 新增 `focusRowHeight` 与 `showsFocus` 参数，窗口高度随开关同步（沿用省钱灯行的观察逻辑）。
- 「更多」菜单新增：开始/暂停/继续（标题随阶段变化）、跳过本次休息、推迟休息 5 分钟、专注时长（25/45/60/90 分钟）、休息时长（5/10/15 分钟）、重置专注计时、在 Mini 条显示专注倒计时。改时长不截断正在进行的一轮，下一轮生效。
- CLI 新增 `energyctl focus start|pause|resume|skip|postpone|reset`，`status` 增加 `focus` 字段（`phase`、`paused`、`remainingSeconds`、`workMinutes`、`breakMinutes`、`completedRounds`、`postponesUsed`、`rowVisible`）。
- 回归：新增 `Tests/WorkSessionTests.swift` + `scripts/test-focus-timer.sh`（19 组、70+ 断言，覆盖暂停/推迟上限/睡眠迟到/持久化/时长夹取/铃声 WAV 结构）；新增 `WorkSessionSelfTest` 接入 `--self-test`（Store 接线、行开关持久化、改时长下一轮生效、铃声合成）；`ControlSelfTest` 增加 focus 的 CLI 路由与行高断言；`Tests/MiniLayoutSnapshots.swift` 新增 `focus` 与 `focus-break` 两个快照场景。
- 验证：`swift build`（MacOSX26.5 SDK）通过；`--self-test` PASS；`test-focus-timer.sh` PASS；`test-mini-layout.sh`（含新场景，五档 × 深浅色）PASS；`test-dashboard-layout.sh` PASS；`check-ui-style.sh` PASS。已覆盖安装到 `~/Applications/算力环.app`（v1.5.8 / 95）并现场触发两个阶段：工作到点切休息并生成 `bell-classOver.wav`（185,264 字节），休息到点切下一轮并生成 `bell-classStart.wav`（238,184 字节），`energyctl status` 的 `focus` 字段与界面行一致。尚未验证：真人听感与音量是否合适、真实 45 分钟挂机、合盖睡眠后返回。
- Mini 条排版修复（用户反馈「页面排版有问题」后逐条核对）：拖拽提示从挂在网格左侧的图标改为一根居中的短横线——原图标垂直居中于整块网格，正好落在第二行数字旁边，读起来像「⠿195.1」，且占掉 14 pt 水平空间；列分隔线原来每行画 34 pt 一小段，三行下来是六段碎线，改为一次贯通的 overlay；新增 `EnergyPanelLayout.contentInset = 10`，网格（原 22 pt）、建议行（原 6 pt）、雷达行与待命行（原 8 pt）三套左边缘统一到一条竖线，行间分隔线也跟着内缩；建议行与今日行之间去掉挤在一起的视觉噪音；推荐账户取消整块底色（会被读成「选中一格」，还会横穿列分隔线），改为标题前 `sparkles` 用主色。
- Mini 条瘦身（用户反馈「已经不迷你了」）：宽度 320 → 296 pt，账户行高 58 → 50 pt，建议行 / 雷达行 / 省钱灯 / 专注行 22 → 20 pt，待命行 38 → 32 pt，网格上下内边距 6 → 4 pt；`EnergyTypography.Mini` 整体降一档（value 20 → 17、caption/label/sub 10 → 9.5、signal/unit 12 → 11）。9 账户 + 专注行 + 省钱灯行时窗口由 320×306 收到 296×275（面积 -17%），实测 `energyctl status` 的 `frame` 为 296×275。
- 界面大小新增 `0 档 · 界面 -10%`（`CompactPanelSize.level0`，scale 0.90），`energyctl size` 接受 0..5；标准档仍为 1 档。
- 回归：`test-mini-layout.sh` 六档 × 深浅色共 172 张快照全部 PASS；`check-ui-style.sh` PASS；`--self-test` PASS；`test-focus-timer.sh` PASS。
- 说明：本机只有 Command Line Tools（无 Xcode），整包构建需显式指定 `CODEX_PET_ENERGY_SDK=/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk` 并加 `--disable-sandbox`；默认 SDK（27.2）缺少 `SwiftUIMacros` 插件会直接报错。
- Mini 状态条裁切修复：专注 / 省钱灯 / 倒计时合并进 20 pt 状态条后，各项仍按整行宽度排版，塞进 1/3 宽（约 98 pt）时在行中间被 `.clipped()` 硬切且不出现省略号。现在按当前实际显示项数确定性降级：1 项保留完整文案，2 项用图标 + 短文案，3 项只留 SF Symbol 图标；判定落在 `EnergyPanelLayout.statusStripPresentation(for:)`（配合 `statusItemMinimumLabelWidth` / `statusItemMinimumCompactWidth`），不依赖运行时测量。移除 `.clipped()`，单项改用 `lineLimit(1) + truncationMode(.tail)`；三个状态按钮新增带默认值的 `presentation` 参数，原有调用与点击 / help / 无障碍标签不变；状态条 20 pt 与底部 92 pt 高度不变。
- 文档契约同步：UI 设计规范与 CLI 文档更新为当前 Mini 契约——底部固定 92 pt（建议 20 + 状态条 20 + 雷达 20 + 待命 32）、状态行开关不再改变窗口高度、Mini 高度 = 50 × 账户行数（最多 2 行）+ 4 + 92 + 9、最多 2 行共 6 个账户（其余从总览访问）、账户行高 50 pt；`docs/CLI.md` 的旧尺寸数字标注为历史值。

## 未发布（2026-10-30）· Grok Bot 原生额度与恢复观测（v1.5.7 · 第 94 版）

- 异步待机包安装验证（2026-10-30）：按用户授权正常退出旧版、保留备份，将已验证候选覆盖到 `~/Applications/算力环.app` 并重启。运行进程已更换，安装版 SHA256 与候选一致（`a554d9b93745863d633279b4e1c1b7098cb245c6d2b742525194fda06f10f6a0`）。Mini 界面正常，待机保持关闭，保留原“可视待命”偏好；单击进入再次确认，3 秒后自动取消，未点击第二次。CLI 核对 active/pending/failed/timedOut 均为 false；未执行真实熄屏。

- 此前待机异步候选（验证阶段未安装）：熄屏命令改为后台异步执行，默认 5 秒触发超时取消；正常退出先取消并等待所有子命令回收，保持主线程响应。独占 waitpid 回收和同锁发信号避免 PID 重用竞态，CLOEXEC 默认关闭无关继承句柄；失败、超时、低电量与停止会正确释放防睡眠断言，迟到回调不能重新启用待机，异步模式回退同步落盘。
- 本轮验证：专用命令测试（含 40 轮退出/取消竞争及 FD 继承探针）、整包调试构建、签名校验、应用自检与真实进程级防睡眠断言/无害子命令清理测试均通过。候选位于 `.build/standby-async-validation/app/算力环.app`，SHA256 为 `a554d9b93745863d633279b4e1c1b7098cb245c6d2b742525194fda06f10f6a0`；沿用源码 v1.5.7/94，与已安装包以路径及哈希区分。验证阶段未改动安装包；未实际熄屏，锁屏后 AI 连续运行及 24 小时稳定性未验证。底层系统启动或回收异常缓慢时，完整清理可能超过 5 秒；强制结束进程或断电不属正常退出保证。

- Grok 包安装验证（2026-10-30）：按用户授权覆盖安装并重启 `~/Applications/算力环.app`，运行版本为 v1.5.7 / 94，安装版与已验证候选的二进制 SHA256 一致（`41a3102b73e2379bf6ca8d5153fc028eb28dbfb8691a9024c58c47a521779e32`）。原生接口及真实账户页均显示本周剩余 0%、已用 100%，预计于上海时间 2026-11-03 14:54:17 恢复；手动刷新后成功同步时刻已推进，读取状态为 ok。该安装包对应此前 Grok 调试构建，不包含下述后续待命源码修改；跨周期实际重置仍待发生后观测。

- 修正读取来源：改读 Grok Bot 自己的活动账户及原生 `GetSandUsageStatus` 接口，不再用另一份 Cursor 登录账户与计费读数代替。可识别的团队标识使用官方 `x-cursor-team-id`；当前原生加密团队标识明确提示暂不支持，避免误查个人额度。
- 只在内存中解密 access token；钥匙串使用「Grok Bot Safe Storage」。不保存 token，不代刷新登录，不跟随网络重定向。
- 恢复时间使用服务端 `nextResetTimestampUtc`，不硬编码每月。账户页展示最近成功同步、预计恢复与本机重置观测。额外临时重置没有可靠概率数据，保持未知。
- 保留每 5 分钟刷新，到恢复时间额外定向复查。最小历史按身份哈希隔离：周期结束已过且服务端推进周期时报告更新，同时额度回升才报告观测到周期重置；同周期回升只提示原因待确认。
- 增加原生解析、活动账户/团队隔离、重置历史和恢复点调度的离线回归；补齐现有余额/可靠性脚本遗漏的编译入口。
- 此前状态：使用本机已有 MacOSX26.5 SDK 完成调试构建、签名校验与应用自检；离线解析、余额、重置历史及 47 项可靠性检查与雷达回归通过。真实账户查询在 55 秒内未完成，读数未验证；候选尚未安装、尚未发布。以上检查发生于下述待命修改之前，不能代表新修改已通过整包构建。
- 此前待命修正（当时未重建安装）：按用户反馈将熄屏方式从亮度归零改为只阻止电脑空闲睡眠并请求 macOS 显示器真正休眠；唤醒后允许系统解锁，可视方式仍可保持屏幕亮着。保留旧版亮度恢复与低电量保护。待命模块独立类型检查与注入式冒烟通过；完整 SwiftPM 调试构建受当前 Command Line Tools 缺少 `SwiftUIMacros` 插件阻断，真实显示器和后台 AI 连续运行仍待现场验证。

算力环的版本号、构建号、构建日期与改动记录，方便核对正在使用的版本。

- **版本号**：`Resources/Info.plist` 的 `CFBundleShortVersionString`，语义化版本（主.次.修订）。
- **构建号**：`Resources/Info.plist` 的 `CFBundleVersion`，每标记一次新的本地构建递增；当前源码为第 94 版；异步待命候选已覆盖安装并重启，真实熄屏未验。
- **构建日期**：打包时由 `scripts/build-app.sh` 写入 `CFBundleBuildDate`（Asia/Shanghai 当天），源码中不写死。
- 应用内查看位置：浮窗展开后的**顶部标题栏第三行**（`v1.5.7 · 第 94 版 · 构建日期以实际打包为准`）、**更多 → 关于 算力环**、以及 `energyctl status` 返回的 `version` / `build` / `buildDate` 字段。
- 应用包运行时按 App 包内的真实值显示；直接 `swift run` 或快照测试等未打包运行时显示「开发版」，不虚构版本号。

## 版本速查

| 版本 | 构建号 | 构建日期 | 状态 | 摘要 |
| --- | --- | --- | --- | --- |
| v1.5.9 | 96 | 2026-11-03 | 本地构建，未发布 | Mini 条排版对齐修复 + 尺寸瘦身（296 pt 宽）、新增 0 档界面大小、铃声改为铁钟敲击 |
| v1.5.8 | 95 | 2026-11-03 | 本地构建，未发布 | 新增专注倒计时：45 分钟工作 / 5 分钟休息、到点响铃与休息卡片、Mini 条专注行 |
| v1.5.7 | 94 | 2026-10-30 | Grok 包已本机安装；异步待命候选已安装，真实熄屏未验 | Grok Bot 原生额度与恢复观测已真实读取；熄屏待命修正待整包与现场验证 |
| v1.5.6 | 93 | 2026-10-29 | 本地构建，未发布 | 新增 ZCode（智谱 Z.ai coding plan）与 Grok Bot（Cursor 套餐）两个账户 |
| v1.5.5 | 92 | 2026-10-29 | 本地构建，未发布 | 单一待命开关支持暗屏待命与可视待命，选择可持久保存 |
| v1.5.4 | 91 | 2026-10-29 | 本地构建，未发布 | 暗屏移除覆盖和抢焦点；逐屏读回结果；保存原亮度，支持菜单、全局快捷键和 CLI 恢复 |
| v1.5.3 | 89 | 2026-10-29 | 本地构建：未打 tag、未发布 | AI 24小时待命改为真熄屏：内置屏亮度 0、外接屏 DDC 亮度 0（背光真灭，非黑图），不锁屏不改系统安全设置；不可控屏幕退回黑幕兜底 |
| v1.5.2 | 88 | 2026-10-29 | 本地构建：未打 tag、未发布 | AI 24小时待命改为全屏黑幕：黑屏但不锁屏，唤醒后 20 秒无操作自动再次黑屏；修复待命时系统锁屏导致 Codex 中断（含展开收起动画同步） |
| v1.5.2 | 87 | 2026-10-29 | 本地候选：未发布、待体验验收 | 调整浮窗展开收起动画同步 |
| v1.5.1 | 86 | 2026-10-29 | 本地构建：未打 tag、未发布 | 界面排版、用量页和窗口交互优化 |
| v1.5.0 | 85 | 2026-10-29 | 本地构建：未打 tag、未发布 | Mini 条新增 AI 24小时待命：阻止系统空闲睡眠并立即关闭显示器，屏幕关闭后 AI 后台任务继续运行；Mini 行两次点击确认，退出应用恢复默认休眠；使用电池且电量 ≤15% 时自动关闭 |
| v1.4.4 | 83 | 2026-10-26 | 本地构建：未打 tag、未发布 | 新增 Gemini 账户（Gemini 应用登录态 + 官方 5 小时 / 每周限额）；十个账户的 Mini 条、总览、账户页与今日用量 |
| v1.4.3 | 82 | 2026-10-24 | 本地构建：未打 tag、未发布 | 省钱灯新增免费模型监控（Hy4 夜间免费 / Hy3 / Step-5 限免）；Mini 推荐改为能力门槛 + 最多两条强模型优惠；修复 Mini 窗口不随账户隐藏重算与 6pt 结构溢出；测试链修复 |
| v1.4.2 | 81 | 2026-10-24 | 本地构建：未打 tag、未发布（另一工作区副本） | 新增 Qoder CN 与 Trae CN 账户（本机登录态 + 官方 Credits 额度）；九个账户的 Mini 条、总览、账户页与今日用量 |
| v1.4.1 | 80 | 2026-10-24 | 本地构建：未打 tag、未发布 | 新增 WorkBuddy AI（国际版）与百度搭子账户；Mini 条 3 列多排、背景半透明；修好今日用量页裁切 |
| v1.4.0 | 75 | 2026-10-23 | 已公开发布（Apple Silicon），发布日 2026-10-24 | 多账户总览、今日用量、重置雷达；更名「算力环」；新增版本信息与省钱灯 |
| v1.3.4 | 72 | 2026-10-22 | 已公开发布（Apple Silicon） | 双源重置雷达；仓库更名后首个公开版 |

自上一公开版到本版：版本号 +1 个次版本（1.3.4 → 1.4.0）；构建号 +3（72 → 75），即第 73、74、75 版均为 v1.4.0 的构建，其中第 75 版为公开发布版。更早的本地构建（第 35 版、第 71 版）未公开发布、只在本机备份中可见，不在此追溯。

## 未发布（2026-10-29）· 新增 ZCode 与 Grok Bot 账户（v1.5.6 · 第 93 版）

- 新增 `BalanceProvider.zcode`：读 ZCode 客户端自己的登录态，不需要钥匙串、不弹授权框。`~/.zcode/v2/credentials.json` 里的值是 `enc:v1:` + `base64url(iv).base64url(tag).base64url(密文)`，密钥是 `SHA-256(secret)`，secret 取 `ZCODE_CREDENTIAL_SECRET`，没有时用 `zcode-credential-fallback:darwin:<home>:<用户名>`（与客户端实现一致），AES-256-GCM 解密后只取 `zcodejwttoken`。
- 额度：`GET /api/v1/zcode-plan/billing/current?app_version=<客户端版本>`，`Authorization` 直接放 JWT（不带 Bearer，与客户端一致）。返回套餐与权益上限，按 `entitlement_id` 与日志里的用量快照对齐，展示每个模型的剩余 token 与百分比；同一模型出现在多个套餐时只留剩余比例最低的一份，未到 `effective_at` 的活动额度不计入可用量。
- 用量：`/billing/balance` 需要客户端内部参数，外部调用一律 400，所以用量改从客户端自己的日志 `~/.zcode/v2/logs/<日期>.log` 里读最后一条 `billing/balance 请求完成` 的完整响应（按括号配平截取 `payload`，不是按引号截断）。ZCode 没运行过时只显示额度上限并标记「额度用量待同步」，网络失败时退回本地快照。
- 新增 `BalanceProvider.grokbot`（Grok Bot）：它是 Cursor 系的桌面客户端，用量与 Cursor 套餐共用一份账，所以读 Cursor 自己的登录态——`state.vscdb` 的 `cursorAuth/accessToken` 是 `cursor-safe-storage:v1:` + base64(Electron safeStorage 密文)，按 Chromium `v10` 方案解密：钥匙串「Cursor Safe Storage / Cursor Key」的口令经 PBKDF2-HMAC-SHA1（`saltysalt`、1003 轮、16 字节）派生 AES-128-CBC 密钥，IV 为 16 个空格。
- 额度：`POST /aiserver.v1.DashboardService/GetCurrentPeriodUsage`（本期已用百分比，自动选模型与 API 分开）+ `GET /auth/full_stripe_profile`（会员类型）；卡片显示本期剩余百分比、自动/API 两个窗口与重置时间。
- 两个账户都支持 `sources.json` 的 `zcode.enabled` / `grokbot.enabled` 开关；`scripts/test-balance.sh` 补上两个客户端的编译与解析用例（含凭据容器解密往返、日志行括号配平、无用量与未生效额度的降级）。
- 说明：本轮只验证到解析与真实读取层——本机只有 Command Line Tools，缺少 SwiftUI 宏插件，整包 `swift build` 无法完成，`scripts/build-app.sh` 需要装有 Xcode 的环境再跑一次。

## 未发布（2026-10-29）· AI 24小时待命屏幕保持关闭 + 五页签与资讯

### AI 24小时待命：黑幕升级为真熄屏（v1.5.3 · 第 89 版）

- 反馈：黑幕方案虽然不锁屏，但屏幕仍通电显示纯黑图，用户担心耗电、漏光与长期显示黑图的拖影/残留风险，要求屏幕真正熄灭。
- 新增 `DDCDisplay`：移植 m1ddc 思路，通过外接屏的 `DCPAVServiceProxy`（Location=External）调用私有 `IOAVServiceReadI2C` / `IOAVServiceWriteI2C` 做 DDC/CI 读写，VCP 0x10 亮度可写 0 并回读校验（HKC G27H2Max 实测通过）。
- 新增 `DisplayOffController`（取代 `ScreenBlackoutController`）：内置屏用私有 `DisplayServicesSetBrightness` 亮度归 0，外接屏 DDC 亮度归 0，两者都不可控的屏幕退回全屏黑幕兜底；熄屏屏幕上盖透明捕获层（只接输入不显图），黑幕兜底屏仍是黑幕。
- 不调用任何系统关屏接口、不改锁屏策略；会话保持解锁，Codex、网络和后台任务继续运行。
- 停止待命或退出应用时把亮度恢复为熄屏前原值（逐屏记录），点击、滚轮或按键立即恢复；20 秒看守逻辑保持不变。

### AI 24小时待命：改为全屏黑幕，黑屏但不锁屏（取代下方 pmset 方案）

- 现象：开启 AI 24小时待命后 Codex 任务被锁屏打断，屏幕亮起时停在全屏锁屏界面。
- 原因：本机「系统设置 → 锁定屏幕 → 进入睡眠或开始屏幕保护程序后需要密码」为「立即」，macOS 没有只让显示器休眠、不锁屏的公开接口；`pmset displaysleepnow` 在熄屏的同时必然锁屏。
- 改为 `ScreenBlackoutController`：为每个显示器创建无边框黑幕窗口（`screenSaver + 1` 层级，覆盖菜单栏、程序坞和全屏空间），不调用任何关屏接口；会话保持解锁，Codex、网络和后台任务继续运行。
- 防休眠断言升级为 `[.idleSystemSleepDisabled, .idleDisplaySleepDisabled, .userInitiated]`，黑幕期间显示器不进入系统休眠，20 秒看守逻辑保持不变：点击、滚轮或按键移除黑幕并恢复之前的应用，之后 20 秒无输入自动重新盖上。
- 移除 `pmset` 调用与 1/2/4/8/16/30 秒补关任务；`NightWatchSelfTest` 改为验证黑幕显示 / 移除次数、看守冷却、低电量自动移除与停止后不再操作。
- 代价：显示器仍通电，背光持续耗电，外接屏可能有轻微漏光；合上 MacBook 上盖仍会休眠。

### AI 24小时待命：屏幕被意外唤醒后自动再关

- 现象：Mini 条显示「AI 24小时待命 已待命」，但键盘、触控板或 USB 接收器的残余事件会在 `pmset displaysleepnow` 后立刻唤醒显示器；`pmset -g log` 可见 6 秒内 off/on 反复三次，旧版仅 1 秒、3 秒两次补关，最终屏幕仍亮着。
- 补关节奏延长为 1、2、4、8、16、30 秒，覆盖 USB 设备 600 秒 `UserIsActive` 之外的短时输入。
- 新增显示器看守：每 2 秒检查一次，主屏已熄灭时不动作；屏幕亮着且任意输入空闲 ≥20 秒时再次熄屏，两次熄屏请求至少间隔 5 秒，避免和用户正在进行的操作打架。
- `NightWatchSelfTest` 新增看守用例：刚开启、短空闲、达到 20 秒、冷却时间内、冷却结束、屏幕已熄灭、停止后均验证不会多关或漏关。
- Mini 行与「更多」菜单的提示同步说明「20 秒无操作会自动再次熄屏」。

### AI 24小时待命：改名与防误触

- 「AI 通宵 / 夜间 AI 通宵模式」统一改名为「AI 24小时待命」，覆盖 Mini 行、菜单、提示、CLI 文档与使用说明。
- Mini 行高度由 22 pt 提高到 38 pt，扩大点击热区；Mini 条底部合计由 66 pt 变为 82 pt。
- Mini 行改为两次点击确认：第一次显示「确认开启 / 确认关闭」，3 秒内再点才执行，超时自动还原；确认态保存在 `EnergyStore`，真实鼠标点击和键盘/辅助功能走同一条路径。
- 确认态显示「再点一次 · N 秒后取消」的逐秒倒计时（3→2→1），右侧按钮同步显示「确认开启 · N」，倒计时结束自动退出确认态。
- 「更多」菜单保持一次点击切换；低电量自动关闭、CLI 与状态字段不变。
- 自检更新：首次点击不启动、第二次点击启动 / 停止、确认态清理与耗时文案。

### 模型榜：修复「热度」榜为空

- 现象：模型榜的「热度」页签没有任何行，但同一页的能力榜正常。
- 原因：OpenRouter rankings 的 `model_permaslug` 带发布日后缀（如 `minimax/minimax-m3.1-flash-20261019`），模型 API 的 `id` 不带日期（`minimax/minimax-m3.1-flash`）或只带 `-MMDD`，旧代码用原始字符串查用量，19 条用量全部匹配失败。
- 匹配前统一去掉 `-YYYYMMDD` / `-MMDD` 后缀；同一基础模型的多个版本取用量最大的一条，并在热度榜按基础模型去重。
- 离线用真实 rankings 页面验证：19 条用量解析成功，热度榜输出 16 行（去重后），首行为 DeepSeek V4.1 Flash（近一周 39.6T tokens）。
- 回归：`ModelLeaderboardTests` 新增日期后缀规范化与带日期用量匹配断言。

### 页签重排：省钱灯升为一级，新增「情报」

- 展开页固定五栏：总览 / 账户 / 用量 / 省钱灯 / 情报；省钱灯不再需要从 Mini 行或总览返回链接进入，页头返回按钮移除。
- 「情报」用左侧胶囊切换重置雷达 / 模型榜 / 资讯；切走再切回会恢复上次停留的子页（保存在 `UserDefaults`，键 `energy-last-intel-mode`）。
- 「更多」菜单新增「打开模型榜」「打开资讯」；`energyctl show` 支持 `leaderboard` 与 `news`。
- `energyctl status` 新增 `lastIntelMode` 与 `news`（条数、更新时间、失败来源）。

### 情报 · 资讯

- 新增 `NewsClient`：并发抓取 OpenAI News、Hugging Face Blog、Hacker News、TechCrunch AI、The Verge AI 与量子位六个公开 RSS/Atom；每 30 分钟自动更新，手动刷新最短间隔 60 秒。
- 新增 `NewsFeedParser`（`XMLParser`，禁用外部实体）：支持 RSS `item` 与 Atom `entry`、CDATA、`link href`、RFC 822 与 ISO 8601 时间；只接受 http(s) 链接；清理 HTML/实体并截断摘要。
- 新增 `NewsDigest`：按链接与标题去重、按发布时间倒序、无日期条目排最后，默认最多 60 条；`NewsCache` 保存到 `~/Library/Application Support/CodexPetEnergy/news-cache.json`，离线启动可看上次结果。
- 资讯页按今天 / 昨天 / 更早分组，行内显示来源标签、相对时间、两行标题与两行摘要；点击在浏览器打开原文；单源失败只在页头列出「暂缺」，不清空整页。
- `NewsSelfTest` 覆盖 RSS/Atom 解析、CDATA 与实体、非法链接过滤、去重排序、相对时间、子页记忆与刷新路由。

## 未发布（2026-10-27）· 省钱灯推荐口径修正

- **修正「最省」只看绝对低价的错误**：能力 78 的豆包 Mini 曾以 ¥0.5/M 成为「最省」，但它是轻量文本模型，低于能力门槛，不该作为省钱推荐。
- 新增 `PricingEngine.valueScore` / `bestValue`：只有能力 ≥88 的强模型参与，按**性价比（能力分 ÷ 折算单价）**取最高；免费额度仍严格优先于付费。
- 省钱灯详情页与 Mini 条的推荐文案改为「免费 …」优先，否则「性价比 <模型> ¥x/M · 能力 n」；价格行补上能力分与「达标 / 未达标」，弱模型不再隐身在低价后面。
- 折扣推荐从「绝对节省最多」改为「性价比最高」，避免贵模型仅因降价幅度大而插队。
- 自检同步：豆包 Mini 不再进入推荐位，DeepSeek Flash 成为付费性价比首选。

### 模型榜：性价比榜只收近半年上线

- 数据源 OpenRouter `/api/v1/models` 会返回全部 464 个在售模型（含 2023–2025 的旧模型）；页头的「更新于 10-27 12:40」是刷新时间，不代表模型新旧。
- 性价比榜此前对全部已标定收费模型排序，旧的低价模型（Llama 4 Scout 569 天、Qwen3 30B A3B 2507 454 天、GPT-5 Nano 445 天）长期霸榜。
- 新增 `ModelLeaderboardEngine.valueWindow = 180 天`：性价比榜只收近半年上线的已标定模型；更早的旧模型仍保留在能力榜与价格榜，不隐藏、不删数据。
- Python 报告脚本 `model_leaderboard.py` 同步同一口径；榜内说明与页脚注明「近半年」。
- 回归：`Tests/ModelLeaderboardTests.swift` 新增旧模型断言——旧模型在能力/价格榜可见，但不得进入性价比榜。

## v1.5.0（构建 84，构建日期 2026-10-29）· 本地构建

未打 tag、未发布。相对 v1.4.4（第 83 版），本版新增「AI 24小时待命」，用于睡前让 AI 后台任务在屏幕关闭后继续运行。

### AI 24小时待命

- Mini 条底部新增「AI 24小时待命」行：未开启显示「关屏后 AI 继续跑」与「开启」；开启后显示已待命时长与「关闭」；Mini 行需 3 秒内点击两次确认，「更多」菜单一次点击切换。
- 核心机制 `NightWatchController` 使用 `ProcessInfo.beginActivity(options: [.idleSystemSleepDisabled, .userInitiated])`，只阻止系统因空闲睡眠（等同 `caffeinate -i`），不阻止显示器睡眠。
- 开启后异步调用系统自带 `/usr/bin/pmset displaysleepnow` 立即关闭全部显示器（含内置屏与外接屏），并在 1、2、4、8、16、30 秒后继续补关，抵消残余键鼠/USB 事件造成的瞬间唤醒；开启期间每 2 秒看守一次，屏幕被唤醒且 20 秒无输入时自动再关。不需要管理员权限，不修改 `pmset` 配置，不安装后台服务。
- 低电量保护：开启期间随应用时钟每 15 秒读取一次内置电池；使用电池且电量 ≤15% 时自动关闭并释放防休眠断言，Mini 条提示「电量 N%，已自动关闭」十分钟；插电或桌面 Mac 不会自动关闭。
- 再次点击关闭或退出应用时释放防休眠断言，恢复系统默认休眠；应用被强制结束时断言随进程消失，不会留下常驻进程。
- 「更多」菜单同步提供开启/关闭项并显示勾选状态；`energyctl status` 新增 `nightWatch.active`、`nightWatch.startedAt`、`nightWatch.autoStoppedAt`、`nightWatch.autoStopPercent` 与 `nightWatch.notice`。
- Mini 条底部固定增加 38 pt（建议、雷达行各 22 pt，AI 24小时待命行 38 pt，共 82 pt）；省钱灯行与倒计时行仍各 +22 pt，窗口高度按账户行数自动计算。
- 限制：合上 MacBook 上盖仍会休眠（macOS 独立规则），AI 24小时待命只在开盖时有效；长时间运行建议连接电源。文档已写清这两点。
- 测试：新增 `NightWatchSelfTest`，覆盖开关幂等、显示器关闭回调、Store 路由、耗时文案、低电量自动退出与提示过期；Mini 布局快照新增 `night` 与 `night-notice` 场景，AppKit 交互测试覆盖「AI 24小时待命」点击；双击确认由 Store 自检覆盖。

### 免费额度修正（2026-10-28）

- **Step-5-Preview 与 Hy3 均已恢复收费**：从 `PricingCatalog.freeOffers` 移除，不再显示「独家限免 / 推荐 / 0 倍率」，也不再占用 Mini 推荐位；免费额度只剩 Hy4 夜间免费（9/11–10/31）。
- **3 天核验窗口**：`PricingFreeOffer` 新增 `verifiedAt`，`PricingFreeOfferState` 新增 `isVerified`；没有明确结束日期的限免活动超过 3 天未复核会标「待核对」并退出推荐，避免把已结束的活动继续当免费。有官方结束日期的活动（Hy4）仍按日期判断。
- 免费额度区块与 Mini 条同步：待核对的活动不再显示「0 倍率」；页脚说明 3 天核验窗口。
- 回归：`PricingSelfTest` 覆盖 Step-5/Hy3 移除、自定义开放活动的 3 天窗口、以及推荐位不再出现免费 Step-5/Hy3。

### 全平台对照与强模型绿灯

- 省钱灯页新增「全平台价格（OpenRouter 美元价）」：复用模型榜的 464 个在售模型，只列质量分 ≥88、近半年上线的性价比前排；显示美元聚合价与 ≈人民币（固定按 ¥7.1/$ 粗算），低于当前 DeepSeek Flash 时标「比 Flash 便宜」。
- 模型榜行新增 `qualityScore`（统一 0–100：AA 指数按榜内顶格归一，静态表用原始分）与 `blendedUSD`；解决 AA 顶格约 80、不能直接和静态 88 门槛比较的问题。两者为可选字段，兼容旧缓存。
- 红绿灯保持纯价格统计，绿灯旁新增「（强 N）」：其中能力 ≥88 的数量；弱模型再便宜也不算强绿灯。
- 页头日期拆分为「价格 10/24 · 免费 10/28」，避免把免费额度复核日和价格核对日混在一起。
- 回归：`PricingSelfTest` 增加强模型绿灯计数；`ModelLeaderboardTests` 增加统一质量分与美元单价断言。

### 模型榜四榜去掉旧模型（2026-10-29）

- 能力 / 性价比 / 价格 / 热度四榜统一只显示近半年上线的模型；新秀雷达仍看近 30 天。旧模型不再霸榜：GPT-5.4（237 天）、GPT-5.1-Codex-Max（328 天）、GPT-5.2-Codex（287 天）、Claude Opus 4.5（338 天）已从四榜移除。
- 榜内说明与页脚注明「近半年」；KPI 的收录 / 已标定数量仍统计全量，避免误以为模型总数变少。
- Python 报告脚本 `model_leaderboard.py` 同步同一口径（`RECENT_DAYS = 180`）。
- 回归：`ModelLeaderboardTests` 改为断言旧模型不出现在能力/价格榜，雷达仍按 30 天窗口工作。

## v1.4.4（构建 83，构建日期 2026-10-26）· 本地构建

未打 tag、未发布。相对 v1.4.3（第 82 版），本版新增 Gemini 账户，账户总数达到十个（Codex + 九个来源）。

### 新增 Gemini 账户

- `GeminiBalanceClient`：读取 Gemini macOS 应用（`com.google.GeminiMacOS`）的本地登录态。
  - 登录文件 `~/Library/Application Support/com.google.GeminiMacOS/Data/<user>/auth` 为「魔数 + preamble + AES-256-GCM」容器；解密密钥取自钥匙串条目「Gemini Safe Storage / Gemini Keys」的 `KEY_ID_CREDENTIALS`（key id 1，32 字节），`account_config` 决定当前 user 目录。
  - 解密后取 refresh token，经 Google `oauth2/v4/token` 换取访问令牌，再调用 `robinfrontend-pa.googleapis.com` 的 `RobinService/GetUsageInfo`，读取 `GXU_FIVE_HOURLY`（当前 5 小时窗口）与 `GXU_WEEKLY`（每周限额）的已用比例、重置时间与订阅档位。
  - token 只在内存中使用，不落盘、不外传；首次读取需要 macOS 钥匙串授权。
- 账户模型新增 `gemini`：Mini 条主数字为 5 小时窗口剩余、副行 7 天窗口；总览「用量」列显示本窗口已用百分比；账户页显示两个窗口、已用比例、订阅档位与来源说明；今日用量网格显示本窗口已用与周已用。
- Gemini 读取本机保存的登录态，不依赖 Gemini 应用保持运行，Mini 条始终显示（未登录时提示未配置）；其余客户端型账户仍按「自动隐藏未打开应用的账户」隐藏。
- Mini 条排序固定 Codex 第一：其余账户再按「手动置顶 → 使用频率 + 能力」排序，高频打开其他账户不会把 Codex 挤下首位。
- 测试：`Tests/BalanceParsingTests.swift` 新增 Gemini 用量解析、容器加解密、密钥提取与可见性断言；`scripts/test-balance.sh` 与 `test-reliability.sh` 编译新客户端。
- 文档：README、使用说明、隐私与数据同步 Gemini 的来源、读取方式与钥匙串授权说明。

## v1.4.3（构建 82，构建日期 2026-10-24）· 本地构建

未打 tag、未发布。本版基于 v1.4.1（第 80 版）源码线；第 81 版（Qoder CN / Trae CN）在另一工作区副本开发，合并时与本版无文件冲突。改动分三块：

### 免费模型监控（省钱灯扩展）

- `PricingCatalog` 新增 `freeOffers`：WorkBuddy 客户端模型列表 2026-10-24 核对——**Hy4 preview 夜间免费**（9/11–10/31，每晚 23:00–次日 8:00 享免费额度，平时倍率 0.29x）、**Hy3 限时免费**（0.00x）、**Step-5-Preview 独家限免**（0.00x，有限流标记）。
- `PricingEngine` 新增免费窗口判定：活动日期（含起止当天，Asia/Shanghai）→ 分时窗口（`dailyDiscount` 支持跨午夜 23:00–08:00）→ 下一个「免费开始 / 免费结束 / 限免结束」转换点；活动整体过期后不再倒计时。
- **Mini 省钱灯行免费优先**：免费窗口内该行显示「免费 Hy4 0 倍率 · 08:00 结束」（绿灯），免费结束前提示「23:00 Hy4 免费↓」，均优先于「最省」与 DeepSeek 谷时提示；无障碍标签同步。
- 省钱灯详情页新增「免费额度」区块：徽标、状态、有效期与转换倒计时逐行展示。
- `PricingSelfTest` 补 14 条免费窗口断言（半开区间、跨午夜、过期失效、active 优先级）。

### 推荐口径修正（2026-10-25）

- **积分型账户退出排名**：千问办公、Qoder CN 与 Trae CN 统一按「未定额」展示余额，不进入 `AIUsageAdvisor` 推荐池。修复 Qoder「498 / 498 = 100%」因百分比虚高被推荐第一的问题；套餐百分比只说明这一池用了多少，不代表跨账户可用余量。
- **Mini 省掉弱模型**：`PricingSnapshot` 用能力门槛后的 `recommendations` 取代单一 `activeFreeOffer`。免费额度优先，其次按每百万 token 绝对节省排序；能力分低于 88（DeepSeek Flash 90 基线）的 Hy3（86）不再占用 Mini 推荐位，只在省钱灯页展示。
- **评测数据标定**：`PricingCatalog` / `ModelLeaderboardEngine` 记录 Hy4 preview 94、Step-5-Preview 93、Hy3 86 的依据（Code Arena、Terminal Bench、Artificial Analysis、LMArena、DeepSWE 等公开数据），能力分与模型排行榜同源。
- **Mini 优惠行加长**：第二行最多展示两条强模型优惠（如「免费 Step-5 · 5折 DeepSeek Pro」），超过两条显示「共 N 条」；点行仍进入省钱灯页。行高保持 22 pt，窗口总高度不变。
- **中文口径**：千问办公、Qoder CN、Trae CN 的 `Credits` 全部改为「积分」（余额、后缀、套餐说明、今日用量、详情提示与无障碍文案）。
- 回归补强：`PricingSelfTest` 断言白天/夜间推荐顺序与能力门槛，`UpgradeSelfTest` 增加 Qoder 100% 不参与排名，解析与快照 fixture 同步「积分」后缀。

### Bug 修复（来自当日整体 Bug 检查）

- **Mini 窗口高度不随账户隐藏/显示重算**（B0 本体）：`EnergyPanelController` 新增 `compactAccountsObserver`，`hiddenBalanceIDs` / `balances` 变化即 resize 并保持底边；客户端启停、自动隐藏开关不再造成窗口空白或裁切。
- **Mini 内容恒比窗口高 6pt**：`compactBaseSize` 公式计入账户网格 3pt 上下内边距（`compactGridVerticalPadding = 6`）；此前所有场景上下各裁 3pt，即 10-23 截图「上下边界越过」的根因。
- **源码构建号对齐**：`Resources/Info.plist` 构建号从 77 同步到发布线（本版 82），避免重建时版本倒退。

### 测试链修复

- `scripts/test-reliability.sh` 补编译 `DuMateBalanceClient.swift`（新增百度搭子时脚本漏更）。
- `Tests/ReliabilityTests.swift` 读数总数断言从硬编码 5 改为 `BalanceProvider.allCases.count + 1`（deepseek 单独多刷一次），新增来源不再打破回归。
- 回归全量通过：self-test、test-rpc / balance / reliability / project-usage / mini-layout（121 项）/ dashboard-layout / check-ui-style。

## v1.4.2（构建 81，构建日期 2026-10-24）· 本地构建

未打 tag、未发布。相对 v1.4.1（第 80 版），第 81 版新增 Qoder CN 与 Trae CN 两个账户，账户总数达到九个（Codex + 八个来源）：

### 新增账户

- **Qoder CN**：读取 Electron safe-storage 登录文件 `~/Library/Application Support/com.qodercn.app.stable/auth.v1.dat`（`v10` 头 + AES-128-CBC），密钥由钥匙串条目「Qoder CN App Safe Storage」经 PBKDF2-HMAC-SHA1（`saltysalt`、1003 轮、16 字节）派生；解密在内存中完成，token 不落盘、不外传。
- 额度来自官方 `openapi.qoder.com.cn`：`/api/v2/quota/usage` 汇总套餐 `userQuota` 与附加包 `addOnQuota`，`/api/v2/user/plan` 提供套餐名称与到期日。剩余百分比由 `remaining / total` 自行计算，不采用接口中量级含糊的 `percentage` 字段。
- **Trae CN**：读取客户端全局状态 `~/Library/Application Support/Trae CN/User/globalStorage/storage.json` 的 `iCubeAuthInfo://icube.cloudide`。该值是 base64 的「6 字节头 + 32 字节随机密钥 + 密文」，AES 密钥与 IV 由随机密钥经 SHA-512 与内置掩码派生，全程不需要钥匙串；明文带 64 字节 SHA-512 校验，校验失败即拒绝使用。
- 额度来自 Trae 官方 `api.trae.cn/trae/api/v2/pay/ide_user_ent_usage`：优先采用 `usage_summary` 的总额/已用（与客户端自身显示一致），缺失时逐权益包累加 `quota.credits_limit` 与 `usage.credits_amount`；`credits_limit == -1` 显示「不限」且不伪造百分比，没有权益包时提示重新登录或在客户端领取。
- `sources.json` 新增 `qoder.enabled` 与 `trae.enabled` 开关，默认开启。
- 两个账户都按「本机客户端登录态」接入：客户端未运行时 Mini 条自动隐藏，总览页仍保留并给出恢复提示；换号后今日用量基线随之重置。

### 界面与口径

- `BalanceProvider` 新增 `qoder` / `trae`，余额页、总览、账户页、今日用量、使用建议与本地控制接口自动包含九个账户。
- **账户页切换改三列网格**：九个账户排成三行，标题不再被挤成省略号；Credits 类账户的主数字优先显示余额，百分比只画进度条，避免 100% 盖掉实际余额。
- Mini 条按实际账户数自动增行（九个账户为 3 × 3），默认档窗口高度 320 × 224，其余尺寸档等比放大；快照回归覆盖九账户的多排布局。
- 今日用量页改为三列三行；Qoder / Trae 与千问办公同为 Credits 口径，按余额减少累计今日观测值，身份未确认时显示未知。

### 文档

- README、`docs/使用说明.md`、`docs/隐私与数据.md` 补充 Qoder CN 与 Trae CN 的登录态位置、额度接口与隐私边界。

### 验证

- `CodexPetEnergy --self-test` 通过；`scripts/test-balance.sh`、`test-reliability.sh`、`test-mini-layout.sh`（九账户）、`test-dashboard-layout.sh`、`test-mini-interaction.sh`、`test-project-usage.sh`、`test-rpc.sh`、`check-ui-style.sh` 全部通过。
- 真实读数：Qoder 为「398 Credits · Pro Trial · 至 11月7日」；Trae 为「576.9 Credits · 96% · 每月登录积分 500 · 每日签到 100 · 已用 23.1 / 600 · 至 10月31日」。

## v1.4.1（构建 76 → 80，构建日期 2026-10-24）· 本地构建

未打 tag、未发布。相对 v1.4.0，第 76 版加入 WorkBuddy AI 与多排界面，第 77 版调整透明度，第 78 版加入百度搭子，第 79 版把 Mini 条背景改为半透明，第 80 版修好今日用量页被裁切的问题：

### 新增账户

- **WorkBuddy AI（国际版）**：与国内版并列的独立账户。两者走同一套 WBIPC 本机通道协议，区别只在配置目录——国内版读 `~/.workbuddy`，国际版读 `~/.workbuddy-ai`。应用仍不读取或保存任何 token，只向运行中的客户端查询它自己的订阅积分面板。
- `WorkBuddyBalanceClient` 改为按 provider 参数化，不再硬编码国内版；`BalanceProvider` 新增 `workbuddyintl`。
- `sources.json` 新增 `workbuddyintl.enabled` 开关，默认开启。
- **百度搭子（DuMate）**：读取客户端本机登录态后查询官方积分接口 `api/dumate/points/quota_overview`，返回总积分、已用积分、套餐与赠送包到期时间、模型限流状态。Mini 条与详情页按积分口径展示。
- `DuMateBalanceClient`：登录态解密在内存中完成（`auth.json` 的 `cookies` 为 base64，布局 `iv(12) + tag(16) + 密文`，密钥为同目录 32 字节 `.cookie-key`，AES-256-GCM、无 AAD），Cookie 不落盘、不外传；与豆包一致，只用登录态哈希作为「同一账户」判据，换号后今日用量自动重算基线。
- `sources.json` 新增 `dumate.enabled` 开关，默认开启。

### 界面

- **Mini 条账户区改 3 列多排**：每行 3 个账户，行数按实际显示的账户数自动计算（3 个以内仍是一行），标题和数值不再被截断；窗口高度随之自适应（6 个账户为 320 × 182，7 个为 320 × 240）。
- **浮窗背景更透**：浅色主题的白色叠加从 0.72 降到 0.52，深色从 0.16 降到 0.10，减少对桌面内容的遮挡；开启「降低透明度」辅助功能时仍使用不透明背景。
- **Mini 条背景改半透明**：紧凑条是常驻在桌面上的那一层，改用单独的「瞥视」表面——毛玻璃本身降到 0.78 不透明度，叠加色浅色 0.52 → 0.26、深色 0.10 → 0.04，分隔改由细描边和柔和投影负责，工作时不再挡住背后的内容；展开后的详情页仍用原来的实底，保证密集数字的对比度。开启「降低透明度」辅助功能时两层都不透明。
- 今日用量网格从单行 5 格改为多列多排，容纳 6 个以上账户；总览表按 provider 顺序自动多一行。
- 账户页顶部切换、Mini 条自动隐藏、使用建议标签都识别新账户（积分口径）。
- **修好「今日用量」页底部被裁切**：这一页原先在固定高度的窗口里又套了一层内嵌滚动，「今日各 AI 用量」卡片会把项目列表压到只剩一行、其余被窗口底边切掉。现在改为和其他页签一致的整页滚动；账户网格同时收紧为 4 列（7 个账户两行），展开窗口高度 500 → 540，项目列表能直接看到两三名再滚动。

### 文档

- README 账户列表、今日用量口径与数据来源补充 WorkBuddy AI 与百度搭子。
- `docs/价格与折扣.md` 补充 WorkBuddy AI 积分口径。
- `docs/隐私与数据.md` 补充百度搭子登录态解密说明。

### 验证

- `CodexPetEnergy --self-test` 通过。
- `energyctl status` 返回 7 个账户：`workbuddyintl` 为「350 积分 · Free · 已用 0 / 350」，`dumate` 为「10,612.2 积分 · 套餐 剩 9,959.7 / 10,000 · 至 10月31日 · 赠送包 4 个」。
- 第 79 版：Mini 条窗口 320 × 240，7 个账户全部可见，背景半透明；`--self-test` 通过。
- 第 80 版：展开窗口 420 × 540，今日用量页整页滚动、项目列表不再被裁切；`--self-test` 通过。

## v1.4.0（构建 75，构建日期 2026-10-23，发布日 2026-10-24）· 已公开发布

下载包：`CodexEnergyBar-v1.4.0-macOS-arm64.zip`（本地 ad hoc 签名，未经 Apple 公证）。发布地址：<https://github.com/yidiandianzheng/codex-energy-bar/releases/tag/v1.4.0>。相对上一公开版 v1.3.4：

### 信息架构与页面

- 详情页改为「总览 / 账户 / 今日用量 / 重置雷达」四个页签，汇总在前、账户详情其次；总览四列为账户与状态 / 剩余 / 用量 / 恢复，点任意一行进入该账户详情。
- 账户页顶部在 Codex / DeepSeek / 豆包 / WorkBuddy / 千问办公之间切换，选中账户后展示额度窗口、重置时间与用量细节。
- Mini 紧凑条按需显示：豆包、WorkBuddy、千问办公客户端未运行时自动隐藏，打开后自动出现；「更多」可关闭自动隐藏。

### 账户与余额

- Codex：额度窗口、重置时间与接口提供的重置券信息；重置券只展示、不自动使用。
- DeepSeek：官方 `user/balance` 接口，金额保留人民币原币种。
- 豆包：读取客户端本机登录态后查询会员额度窗口，Cookie 不落盘。
- WorkBuddy：通过客户端本机 IPC 只读查询订阅积分。
- 千问办公：通过客户端本机 MCP 通道（Unix socket）只读查询 Credits 余额；有套餐总额时附剩余百分比，免费版不虚构百分比。
- 读数失败保留上次成功值并标记旧数据；各来源独立刷新、互不影响。

### 今日用量与使用建议

- 今日用量区分口径：Codex 今日本机日志 Token、豆包本时段用量、DeepSeek 今日观测消耗；WorkBuddy 与千问办公无法确认身份或基线时明确显示「今日观测未知」。
- 项目 Token 按上海时区自然日统计本机 `~/.codex/sessions` 与 `archived_sessions`，总量为输入 + 输出，缓存输入与推理输出不重复相加。
- 使用建议由本机规则计算，按各账户最紧的限制窗口判断，不调用外部推荐 API；所有账户都不可用时不指定推荐。

### 重置雷达

- 参考两个免费公开来源（Codex Resets、codex-reset.com），单源有效时自动回退；两源同为未来 24 小时窗口时等权平均。
- 来源预告与预测概率分开显示；预告撤回、重置完成、来源过期或超过预告时刻 2 小时后清除预告与倒计时。
- 主数字优先采用站点公布的承诺信号（commitment signal），节奏模型值仅作参考；接口返回 HTTP 200 错误负载时保留上一份有效数据，不再用空对象覆盖。

### 省钱灯（价格灯）

- Mini 条常驻一行「省钱灯」：显示此刻最省的模型、DeepSeek 峰谷状态与绿灯数量；点这一行进入价格详情。
- 详情页展示各模型/渠道的折算价（含缓存命中价）、峰谷时段、下次变价时间与价格日历；单价按人民币与积分分开列出。
- 价格数据为本地内置、不联网抓价，核对日期 2026-10-23 20:50；超过 30 天未核对时提示「价格待核对」。

### 版本信息与更新日志

- 新增 `AppVersionInfo`：从 App 包读取版本号、构建号与构建日期，统一按 Asia/Shanghai 格式化。
- 标题栏第三行显示版本摘要；「更多 → 关于 算力环」显示完整版本与构建日期；`energyctl status` 增加 `version`、`buildDate` 字段。
- 构建脚本在打包时写入 `CFBundleBuildDate`，可用 `CODEX_PET_ENERGY_BUILD_DATE` 覆盖；布局快照的演示包沿用真实版本信息。
- 新增本更新日志，并在 README、使用说明、UI 设计规范、CLI 文档中补充版本信息的查看位置。
- 变更规模：v1.4.0 主体提交 `da08076` 涉及 88 个文件（+5114 / −559）；省钱灯、千问办公、版本信息与文档随后由提交 `dd70d09` 补齐（54 个文件，+2865 / −130）并据此发布。

### 验证

- `CodexPetEnergy --self-test` 通过（额度解析、余额解析、重置雷达、布局几何、版本信息等套件）。
- `./scripts/check-ui-style.sh`、`./scripts/test-mini-layout.sh`、`./scripts/test-mini-interaction.sh`、`./scripts/test-dashboard-layout.sh` 通过；标题栏版本信息在浅色/深色、长数值、失败与旧值场景下都完整显示。
- `./scripts/test-balance.sh`、`./scripts/test-reliability.sh`、`./scripts/test-project-usage.sh`、`./scripts/test-rpc.sh` 通过。
- 兼容性：macOS 13 及以上 Apple Silicon；Intel 与旧版 macOS 未逐一验证。

## v1.3.4（构建 72，构建日期 2026-10-22）· 已公开发布

- 桌面查看账户额度、今日项目 Token 与双源重置参考；独立浮窗、五档界面大小、额度/项目/雷达详情与本地 CLI。
- 两个免费公开来源：单源有效自动回退，同为 24 小时窗口时等权平均；预测仅供参考，不视为官方确认。
- 会话与项目统计在本机处理，公开截图使用演示数据。
- 下载包：`CodexEnergyBar-v1.3.4-macOS-arm64.zip`（本地 ad hoc 签名，未经 Apple 公证）。
- 发布地址：<https://github.com/yidiandianzheng/codex-energy-bar/releases/tag/v1.3.4>

## 更早版本

- **v1.3.3（第 71 版）**：更名前「Codex 算力条」时期的本地备份，未公开发布。
- **v1.0.0（第 35 版）**：早期本地版本，未公开发布。
- 公开仓库从 v1.3.4 起提供下载；更早版本只存在于本机，不在本文件追溯。

---

维护约定：发布新版本或标记新候选时，在「版本速查」表顶部追加一行，并新增对应小节（新版本在上）；同时更新 `Resources/Info.plist` 的版本号与构建号，以及 README、`docs/使用说明.md` 中的版本说明。
