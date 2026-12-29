# 更新日志

## 2026-12-29 · 关闭本次动画（v1.5.48 · 第 157 版）

- 全屏休息时点右上角「关闭动画」，计时和音乐继续，下次休息照常出现。
- 右键取消勾选「全屏休息动画」可长期改用小卡片。小鱼和小乌共五套动作随机轮播。

- 安装包提供 12 首休息音乐、分段提示音、重置闹钟和 Mac 健康菜单。

## 本机已安装（2026-12-20）· 侧栏待命快捷操作（v1.5.32 · 第 132 版）

- 侧栏在专注计时上方增加「AI 24h 待命」。点击左侧选择可视或熄屏，右侧开关在 3 秒内点两次确认。打开方式菜单会取消未完成的确认。
- 沿用原有待命设置和「更多」菜单。屏高不足时优先保留账户、视频积分和预测。
- Antigravity 的 OAuth client secret 不再写入源码：改从 `~/.config/codex-energy-bar/sources.json` 的 `antigravity.oauthClientSecret`（0600）或环境变量 `ANTIGRAVITY_OAUTH_CLIENT_SECRET` 读取，未配置时该账户给出配置提示。公开仓库推送不再触发 GitHub 密钥扫描拦截。

## 本机已安装（2026-12-20）· 视频算力日期精简（v1.5.32 · 第 131 版）

- LibTV 侧栏保留积分到期和额度更新。小云雀按官网两笔订阅积分发放估算下次更新日。
- 新片场实时查询异常时，匹配的个人空间可显示带核对时间的官网余额记录，仅供参考，最长展示 24 小时。

## 本机已安装（2026-12-20）· 小云雀个人积分与侧栏双预测（v1.5.32 · 第 130 版）

- 小云雀桌面积分不可用时，用官方 CLI 查询个人空间有效积分。只展示真实总额，不混用桌面端的会员分项和发放日期。
- Codex 侧栏展示公共重置预测和重置卡福利预告，可打开雷达查看来源。新片场等视频平台分开提示服务异常、会话异常和超时。

## 本机已安装（2026-12-15）· OpenAI API 余额自动读取（v1.5.32 · 第 129 版）

- 新增「OpenAI API」账户：在 `~/.config/codex-energy-bar/sources.json` 写入 `"openai": { "apiKey": "sk-..." }`（个人账号 Key，或环境变量 `OPENAI_API_KEY`）后，每 5 分钟自动读取平台可用余额、总额 / 已用与最近一笔未过期赠额的到期日，按 US$ 原币种显示，不换算成人民币。
- 余额来自 OpenAI 网页控制台同款的未文档化接口 `GET /v1/dashboard/billing/credit_grants`（官方没有公开的余额查询 API）。项目 Key（`sk-proj-`）没有 billing 权限，固定 403，文案直接点名改用个人 Key；404/410 时提示改回手动登记的「API 订阅权益」卡，该卡保留为兜底不删除。
- 未配置 key 时归入「未配置才隐藏」，不占 Mini 条；配置后常驻（无桌面客户端绑定，登记在 `unmanagedProviderIDs`，排序能力权重 82）。
- 错误正文里可能回显的 `sk-...` 片段替换为 `sk-…`，不进入界面。
- 已通过整包自测、`test-balance.sh`（新增 19 条解析与状态码断言）、`test-rail-visibility.sh` 与 `test-reliability.sh`（补齐脚本编译列表缺的 AntigravityQuotaClient）。

## 本机已安装（2026-12-14）· 视频算力定期自检与过期提示（v1.5.32 · 第 128 版）

- LibTV 返回 `code=401` 时明确写「登录已失效，请在 LibTV 客户端重新登录」，不再报「账户信息无法解析」；小云雀 `ret=1015` 归类为「登录会话已失效」。
- 视频平台失败后按 60 秒、5 分钟、15 分钟退避重试，只重试失败的那个平台；连续失败不再静默。
- 失败行下改显示「上次成功 yyyy-MM-dd HH:mm」，重启后仍保留；不再写「积分到期 未取得」。
- 新增 `energyctl video --check`：输出每平台状态、上次成功时间与失败原因的 JSON，任一平台未成功时退出码为 1，可直接接定时任务。

已通过整包自测、视频算力 fixture 回归（含 401 / 1015 分类与失败行文案）与布局快照。

## 本机已安装（2026-12-14）· Mini 条单色化（v1.5.32 · 第 127 版）

- 贴边竖条的 DeepSeek 行去掉绿色灯点，「谷时 / 峰时」回归次要色，只靠文字区分时段；倒计时仍是主色。
- 横条保留灯的形状（实心 / 半实心 / 空心）但统一改为次要色，Mini 条不再出现绿色。
- 红绿黄价格灯只留在「省钱灯」页，与「省 / 中 / 贵」文字一起使用。

已通过整包自测与 229 张布局快照（含竖条优惠行与横条三种形态）。

## 本机已安装（2026-12-14）· Antigravity 额度与重置时间（v1.5.32 · 第 126 版）

- 新增 Antigravity 账户：读取本机登录钥匙串后只读查询官方额度接口，显示「Gemini 模型」组的 5 小时与每周剩余比例。
- 贴边竖条在 Antigravity 行下逐行写出「5 小时额度」「周额度」的剩余比例与重置时间（北京时间）；没有窗口或读数不新鲜时不占位。Antigravity 关闭时整行收起，账户页与总览仍可查看。
- Antigravity 里 Claude / GPT 第三方模型那组额度不读取、不混入同一行。

已通过整包自测、竖条可见性与重置行容量回归、Mini 布局快照；用真实登录态读回 5 小时 96% / 每周 97% 及两个重置时间。

## 本机已安装（2026-12-13）· 隐藏空重置卡与未登记的 API 权益（v1.5.32 · 第 125 版）

- 贴边竖条只在可用重置卡张数大于 0 时显示重置卡行；没有可用卡或数量未知时整行隐藏，窗口高度同步缩短。
- API 订阅权益只在已登记后占一行；未登记时不再显示「待登记」占位，登记或清空后随刷新出现或收起。

已通过整包自测、竖条可见性与容量回归、Mini 布局快照（含三张重置卡与 API 行热区）。

## 本机已安装（2026-12-02）· 侧栏额度日期（v1.5.32 · 第 124 版）

- Codex 额度窗口逐项显示重置时间。LibTV 和小云雀的平台行下方显示到期信息，逐张重置卡继续保留。

## 本地候选（2026-12-02）· 逐张显示 Codex 重置卡（v1.5.32 · 第 123 版）

- 竖条按可用张数逐张列出重置卡，各自显示到期时间，最近到期的优先。详情缺失时仅标记对应卡片。

## 本地候选（2026-12-02）· Codex 下方的重置卡与 API 权益（v1.5.32 · 第 122 版）

- Codex 下方直接显示可用重置卡张数及最近到期时间，并提供 API 订阅权益摘要。点任一行可进 Codex 账户详情。

已通过整包自测、张数与到期边界回归、竖条容量检查。168 pt 窄栏实测显示 3 张，Codex 主行和两个子行的点击区域互不重叠。[竖条演示](qa/codex-rail-v1.5.32-122/codex-rail.png)。候选待安装。

## 本地候选（2026-12-02）· API 订阅权益与豆包排序（v1.5.32 · 第 121 版）

- Codex 账户新增 API 订阅权益卡。可从官方赠额页核对本期读数，分别记录组织、每期权益、剩余美元与到期日期。
- 豆包在账户列表末尾展示，读取失败或低余额时也保留该位置。

候选包已通过签名、整包自测、权益日期边界与账户排序专项回归。[权益卡演示](qa/api-benefit-v1.5.32-2026-12-02/demo.png)。Mini 保留用户显式置顶。安装留至 2026-12-03；已安装的 120 版二进制指纹已复核。

## 已本机安装（2026-12-01）· 年费参考与价格对比测试（v1.5.31 · 第 120 版）

- 视频预算可按 LibTV 会员公开年费换算积分成本。「价格对比测试」固定模型与规格，列出不同充值方式及平台的单条、整批人民币费用与差额。

实机以 Wan 3.0 720P、8 秒 × 12 条比价。LibTV 至尊版 50,500/月公开活动示例 ¥12.44，切到标准版 ¥25.56，通用积分充值 ¥51.20，小云雀官网参考 ¥102.60。以上按明示的积分配额与本次报价估算，未提交生成任务。通过整包自测、年费与跨平台差额回归及界面检查。上一版备份在 `qa/install-backup-2026-12-01-v1.5.30-3lfzbbkl/算力环.app`。

## 已本机安装（2026-12-01）· 视频模型热度排行（v1.5.30 · 第 119 版）

- 视频预算按 OpenRouter 近七天的视频请求量排序，显示原榜名次及统计日期。点模型左侧箭头展开各平台和分辨率报价。

已通过整包自测、预算与热度回归、界面规范检查。安装后通过原窗口核对 Wan 3.0、Seedance 2.5 的名次及展开/收起。旧版备份位于 `qa/install-backup-2026-12-01-v1.5.29-y5u6xojz/算力环.app`。

## 已本机安装（2026-12-01）· 模型报价与人民币折算（v1.5.29 · 第 118 版）

- 视频预算试算新增跨平台模型规格和单价对比、报价来源与刷新入口。
- 可分别按平台的充值金额与到账积分估算人民币单价、每条费用和整批费用，窗口沿用算力环的字体、卡片及状态色。

已安装启动。通过整包自测、签名和界面样式检查。已验证预算、换算、价目导入与视频来源测试，并在隔离数据窗口核对个人比例保存和清除、平台及规格筛选、浅色及深色布局。[浅色界面](qa/model-prices-v1.5.29-2026-12-01/budget-light.png) · [深色界面](qa/model-prices-v1.5.29-2026-12-01/budget-dark.png)。上一版备份在 `qa/install-backup-2026-12-01-v1.5.28-lyni2t37/算力环.app`。

## 已本机安装（2026-12-01）· Codex 重置卡有效期（v1.5.28 · 第 117 版）

- 贴边竖条的 Codex 账户下方显示重置卡到期时间。有多张卡时优先显示已知最近到期的一张，进入最后 24 小时会突出提示。点击可查看账户的重置卡详情。

已安装并启动第 117 版，浮窗可见。通过整包自测、额度状态与日期边界测试、竖条容量和 168 pt 实际组件渲染及点击热区检查。上一版备份位于 `qa/install-backup-2026-12-01-v1.5.27-sp81g5_c/算力环.app`。

## 已本机安装（2026-12-01）· 积分余额告警（v1.5.27 · 第 116 版）

- WorkBuddy 等积分账户及视频平台的剩余积分低于 300 时标红。300 分及以上使用正常颜色，读取失败或旧数据继续显示相应状态。

关闭 BUG-004。使用 WorkBuddy 和 WorkBuddy AI 演示读数，在 Mini 横条、余额列表、详情、总览四处渲染校验共 24 张图。299.9 积分标红，300 或 1729.7 积分且套餐只剩 3% 均为正常色。另经测试确认 0、299.99、未知、旧数据及三个视频平台的处理。[299.9 分示例](qa/credit-alert-v1.5.27-2026-12-01/workbuddy-299.9-detail.png) · [300 分示例](qa/credit-alert-v1.5.27-2026-12-01/workbuddy-300.0-detail.png)

已安装启动，进程回报 v1.5.27 / 116，浮窗可见。上一版备份位于 `qa/install-backup-2026-12-01-v1.5.26-zqjzhomq/算力环.app`。

## 已本机安装（2026-12-01）· 视频预算与模型积分对比（v1.5.26 · 第 115 版）

- 在总览的视频算力卡按相同条数、时长和分辨率对比模型的单条费用、首轮总额和可重做条数。
- 支持导入 CSV 或粘贴 Excel 价目表，先检查新增、改价和错误行，确认后保存到本机。

第 115 版通过签名、整包自测、样式检查与预算回归。以隔离数据核对 12 条 × 8 秒的同批预算，三个方案的重做余量分别为 8、1、4 条。实际测试窗口内的文件选择、表格预览与确认保存，在隔离目录重新读取到两条报价。[试算窗口](qa/budget-v1.5.26-2026-12-01/budget-light.png) · [导入预览](qa/budget-v1.5.26-2026-12-01/preview-light.png)

本机已安装并启动 v1.5.26，运行进程回报第 115 版、浮窗可见。可执行文件与自测包一致。上一版位于 `qa/install-backup-2026-12-01-v1.5.25-3nvdbaor/算力环.app`。本版不改变 BUG-001、BUG-002 的跟踪状态。

## 已本机安装（2026-12-01）· 升级自检与异常恢复（v1.5.25 · 第 114 版）

- 「更多 → 关于算力环」新增升级自检，可核对运行版本、本版变化和历史问题在本次检查中的状态。
- 总览的视频算力卡支持单独重试异常平台，也可以打开对应官网核对。读取失败时显示原因和本次运行的平台最近成功时间。

验收使用隔离的演示数据。在 520 × 470 的「关于」窗口滚动查看到三个 Bug 条目；在 380 × 450 的视频卡点击两组按钮，分别命中各自的重试和官网操作。修正小云雀核对链接至实际官网后，使用完整目标地址断言复验。演示环境拦截网址，保留用户的浏览器状态。另经并发回归验证，只重试一个平台时其余平台的请求次数与读数均保持稳定。

BUG-001、BUG-002 的真实账号余额仍待复核。第 3 项[预算试算示意图](design/video-budget/重做余量示意.png)使用示例单价，保留为设计稿。

本机已安装并启动 v1.5.25。运行进程回报第 114 版、浮窗可见，安装的可执行文件和已验证候选一致。旧版备份位于 `qa/install-backup-2026-12-01-v1.5.23-qlxrid6u/算力环.app`。

## 本地候选（2026-11-30）· 贴边竖条状态文案（v1.5.24 · 第 113 版）

- 贴边竖条的账户和视频算力区将「未配」显示为「没充值」。悬停与辅助功能继续显示原有的具体原因。

## 已本机安装（2026-11-30）· 功能、界面与流畅度检查（v1.5.23 · 第 112 版）

- Shotlab 余额查询在运行期间排空输出管道，解决大量输出导致的假超时。结构化错误从标准输出和标准错误读取，失效登录显示可操作的提示。
- Mini 今日用量显示读取失败或保留上次统计的状态，悬停与 VoiceOver 使用同一口径。视频总览和竖条详情显示新片场「创作币」，总览及竖条的无障碍文案明确标出旧数据。
- 总览优先保留金额和单位，长套餐名可悬停查看。贴边竖条的缓存账户显示时钟标记，长数字可在列内使用更小的字号。
- 历史归档、额度与现金余额样本移至串行后台写入，正常退出等待已入队写入完成。视频算力卡只让倒计时行逐秒更新，余额更新合并对账户列表的发布。
- CLI 与 MCP 工具说明同步新片场。HTTP 与 MCP 回归校验三个平台的顺序、未知余额与脱敏字段，有效读数允许真实零余额。

620 天合成归档的前台刷新耗时 p95 从 19.06–22.02 ms 降至 0.095–0.126 ms。旧版和候选交替跑四轮，每轮 31 个测点，历史归档、额度样本和现金样本的最新 JSON 均读回一致。实际浮窗帧时间与启动加载耗时待实测。

升级前现场小云雀返回 `ret=1015`，Shotlab 官方命令仍返回 `upstream_error`。离线回归覆盖了 Shotlab 管道输出与登录报错。

候选包已通过 release 构建、签名校验、整包自测和 HTTP／MCP 回归。桌面验证覆盖 204 张 Mini、144 张展开页、8 张最终总览快照，以及竖条布局、应用内模拟右键、拖动与 AX Press。隔离夹具未取得系统键盘焦点，空格键实操待验。

本机已安装并启动 v1.5.23（第 112 版）。签名和二进制校验一致，`energyctl status` 读回构建日期 2026-11-30，贴边竖条可见。旧版备份位于 `qa/install-backup-2026-11-30-v1.5.22-4n5gyohq/算力环.app`。

本版关闭 BUG-003。小云雀与新片场的现场余额读取仍待定位，沿 BUG-001、BUG-002 跟踪。[Bug 记录与升级复测](docs/待办任务.md#bug-记录与升级复测)

## 已本机安装（2026-11-26）· Gemini 恢复读取、视频算力接入新片场 AIGC、豆包免费账号给准确提示（v1.5.22 · 第 111 版）

需求：用户反馈 Gemini 与豆包都在「读取失败」，并要求把新片场 AIGC（`https://aigc.xinpianchang.com/`）的视频算力积分登记进来。约束：不改账户排序、自动隐藏、Mini 布局与使用建议；视频算力仍与编程账户完全分开；不读取、不保存新片场网页登录令牌。

### 行为

- **Gemini**：上游 `GetUsageInfo` 改为只接受 protobuf。实测同一 URL 用 `application/json` + `{}` 直接返回网关 404，换成空请求体 + `Content-Type: application/x-protobuf` 返回 200 与 protobuf 响应。客户端改为 protobuf 请求，并解析 `user_tier`（字段 2）、`usage[]`（字段 3）、`gxu.pct_used`（float32）与 `window_refreshes_at`（Timestamp）；overage credits 不是额度窗口，跳过。旧的 JSON 解析路径删除。
- **新片场 AIGC**：新增视频算力第三平台，只在本机执行官方 `shotlab credits balance --json`（优先 `~/.local/bin/shotlab`，找不到再试 Homebrew 路径）。登录态与令牌刷新由 CLI 自己管理，应用只解析 `wallet.balance_atomic / decimal_places`（或 `display_amount`）与空间名，不读取网页 Cookie 或令牌，不发起生成、上传或消费请求。CLI 缺失 / 未登录显示未配置，读取失败、超时只给原因，不补 0。
- **豆包**：复现确认不是接口或版本问题。当前活跃 Profile（`last_used = Profile 2`）的额度接口返回 `code: 0`，但订阅是「免费体验」、`hasActiveSubscription: false`、`window_limit_section` 为空、`quota_remaining_amount: "0"`；另一个 `Default`（工作）Profile 的登录态已过期（`710012001`）。应用原先误报「接口未返回额度窗口（可能版本已变化）」，现在对「接口正常但没有生效订阅」返回未配置状态，文案为「当前豆包账号是免费体验，没有可读取的订阅额度」；只有 `hasActiveSubscription: true` 但仍无窗口时才保留「接口可能变化」的失败提示。
- 视频算力卡片、贴边竖条、`/video`、`energyctl video` 与 MCP 输出都增加 `xinpianchang` 平台，顺序为 libtv → xiaoyunque → xinpianchang；README、使用说明、API、CLI 与隐私文档同步。

### 验证

- 余额解析测试通过（含 Gemini protobuf 夹具、豆包免费体验 / 活跃但无窗口两种新断言）；视频算力 fixture 测试通过（含 Shotlab 余额解析、状态组合、payload 顺序与 rail 三行兜底）。
- `MacOSX26.5.sdk` release 构建通过；打包后的 `--self-test` 通过。
- 真实登录态验证：Gemini 读回 `Pro 方案 · 本周已用 1%`（当前 5 小时窗口 80%）；新片场读回 `个人空间 · 10,093.4 创作币`；豆包按免费体验账号显示未配置原因。

### 版本与安装

- `Resources/Info.plist` → `1.5.22` / `111`；`CHANGELOG.md` 本条；README 版本行与版本表同步。
- **已安装（2026-11-26）**：旧版备份到 `qa/install-backup-2026-11-26-v1.5.21/`；构建产物 `CFBundleBuildDate 2026-11-26`，二进制 sha256 `400ffe25…`，`codesign --verify --deep --strict` 通过，安装版与组装版哈希一致。
- 已 `open` 启动，`--cli status` 读回 `1.5.22 / 111 / 2026-11-26`；Gemini `ok`、新片场 `ok 10093.4`、豆包 `unconfigured`（免费体验提示）。

## 已本机安装（2026-11-24）· 右键改在浮窗窗口层按事件对象判定，不再猜 currentEvent（v1.5.21 · 第 110 版）

需求：用户反馈「右键很不稳定」，现场在浮窗里（贴边竖条 / 展开页内容区），失败表现是「根本不弹」——不是闪一下消失，是压根不出来，再右键一次可能就行。约束：不改菜单项内容、顺序、文案；不破坏左键点击控件、拖动浮窗（横条整条可拖 / 竖条只有顶部拖拽条）、hover、点按跳转、Esc 收起、窗口显隐；`PanelMenuRouting` 纯函数表与 `--self-test` 的 panel-menu-routing 断言必须继续通过；不安装、不碰用户正在用的进程。

### 行为

- 根因（已在代码与实测日志里二次确认）：1.5.19 / 1.5.20 把「这次是不是右键」的判定放在 `PanelContentView.hitTest(_:)` 里，判据是 `NSApp.currentEvent`（经 `PanelEventProbe.current()`）。但 `hitTest` 会被 AppKit **和** SwiftUI（NSHostingView 的布局、hover 追踪、光标更新、无障碍树构建）在事件分发之外反复调用，`NSApp.currentEvent` 在那些调用里根本不是本次鼠标按下。判成 false 就把右键交还给 SwiftUI 子视图（按钮 / `ScrollView` / `TimelineView`），它们把事件吃掉，`rightMouseDown` 永远收不到 → 菜单根本不弹。同一坐标同一手势，按下去的时机不同结果就不同，这就是「不稳定」。
  - 另一条真实机制同时存在（这次的反例测试把它量化了）：即使不劫持命中，右键还能沿响应链冒泡到容器，所以「背景缝隙能弹、被 SwiftUI 盖住的点不弹」——用户看到的「有时有、多数没有」。修复前这份路由在资讯页 365 个采样点里漏 194 点。
- 修法（路线 A：窗口层拦截）：`EnergyFloatingPanel` 新增 `sendEvent(_:)` 重写与 `interceptMenuTrigger` 回调，事件对象就在手上，用 `PanelMenuRouting.isMenuTrigger(type:modifiers:)` 判一次：命中则转给 `PanelContentView.handleMenuTrigger(_:)` 弹菜单并 `return`，不再下发给 SwiftUI；其余事件 `super.sendEvent(event)` 原样走。`handleMenuTrigger` 只认传进来的这个 event，另加两条守卫（窗口已挂上、点击点落在容器 bounds 内），不读 `NSApp.currentEvent`、不读任何探针。
  - 为什么选 A 而不是 `NSEvent.addLocalMonitorForEvents`：本地事件监视器挂在进程全局，要自己判断「这个右键是不是落在浮窗上」、还要和别的监视器抢顺序，而且同样拿不到「窗口内部怎么派发」的上下文；窗口 `sendEvent` 是事件在浮窗里唯一的入口，判据最窄、最容易验证，失败时也只会退回「不下发」这一种可枚举的行为。本地监视器还必须在退出时精确摘除，多一个生命周期风险点。
- `PanelContentView.hitTest` 里那条「猜当前事件是不是右键就返回 self」的分支**删掉**了，只保留既有的「左键拖动交给本视图」分支（一字未改）。右键 / Control+左键从此不在 `hitTest` 里做判断，因此 SwiftUI 在事件之外反复调 `hitTest`（布局 / hover / 光标 / 无障碍树）也不再有任何误判机会。
- Control+左键：仍与右键等价，但改在窗口层拦截，`PanelContentView.mouseDown` 里那条 `control → rightMouseDown` 分支保留下来（旧代码语义只在这一处定义，直接调用处理器的场景仍走得到）。副作用是这条路径再也不会计入 AppKit 的「左键按下」记账，自测里为它写的抬起补偿成了纯保险。
- 菜单弹出这一步没有换 API：仍是 `PanelMenuPresenter.popUp` → `NSMenu.popUpContextMenu(menu, with: event, for: view)`，与 1.5.20 一字不差。理由：这条路径在本机已被证明「能弹」（用户就是偶尔能弹出来），换 API 等于把唯一确定能工作的一环也变成未知；而它同时也是状态栏图标右键用的那条调用，accessory 型 App 从状态栏右键不会抢焦点。实际会不会让 App 变 active 无法在进程内测出来（自测把弹出替换成记录器），所以没有为它加任何「事后 deactivate」之类的补丁，避免引入无法验证的行为。
- 不改的部分：菜单项内容 / 顺序 / 文案 / 快捷键、左键点击控件、拖动浮窗（横条整条 / 竖条仅顶部拖拽条）、hover、点按跳转、Esc 收起、窗口显隐与尺寸形态切换、额度采集与只读 CLI / HTTP / MCP，全部未动。
- 追加修复（QA 复审发现，同一轮内修掉）：拖拽中按右键时，菜单是模态的、会接管事件队列，左键抬起再也回不到 `mouseUp`，于是 `pointerTracking` / `dragWindowOrigin` / `trackingCompact` 三个状态滞留 —— 之后竖条账户行点不开（`hitTest` 因为 `pointerTracking != nil` 把之后每次左键都收归容器）、下一次点击按上一条拖拽起点重算位置导致窗口瞬移（实测 156pt），并把错误坐标写进 `UserDefaults`。现在 `handleMenuTrigger` 在弹菜单前调 `endInterruptedDrag()`，口径与 `mouseUp` 一致：只按下没移动过不调 `dragDidEnd()`，真拖过就按用户拖到的位置收尾并持久化、贴边吸附照旧。QA 的边界脚本 `qa/right-click-2026-11-24/tools/run-panel-menu-trigger.sh --require-no-hazard` 由「核心 55 通过 + 3 条隐患复现（退出码 2）」变为「核心 58 通过 + 隐患探针全通过（退出码 0）」。

### 验证

- `--self-test` 通过（退出码 0，含 panel-menu-routing 断言），`scripts/check-ui-style.sh` 通过。
- `--right-click-self-test`（构建产物，11 组形态 / 页面 × 网格 18）通过（退出码 0）：**网格采样 3941 点、右键弹出 3941 次（3941/3941）**；每组另有 Control+左键 50~54 点全弹、纯左键 33~36 点零误弹、右键 / Control+左键 / 「更多」 / 状态栏四路菜单指纹 46 行逐项一致。加密网格 `--grid 40` 重跑同样通过（**18412/18412 点**，退出码 0）。
- **新增 F 段（正面证据，消除旧盲区）**：不装任何探针、不合成 `NSApp.currentEvent`，直接把事件交给窗口的 `sendEvent`，整片网格 + 点名区域逐点右键 —— **3966/3966 点全部弹出**，且记录器在每次弹出时取证的「`currentEvent == nil` 且未装兜底事件」次数为 3966/3966。旧盲区是 A 段先 `PanelEventProbe.install(...)`，`current()` 恒有值且恒是右键，3974 点全过却从没验证过真实的 `currentEvent` 判定路径；现在 F 段在 `currentEvent` 恒为 nil 的条件下仍然是全弹，说明判据只可能来自事件对象本身。
- **新增 G 段（反例，证明 F 不是空转）**：同一批点、同样「没有当前事件」的条件，用逐行复刻修复前路由的 `BaselinePanelContentView` 再跑一遍 —— 旧实现只弹出 348/350（横条）、323/331（竖条）、345/365（8 个展开页各漏 20 点）、171/365（资讯页漏 194 点），合计漏 364/3966 点，这 364 点全部被这次修复救回（`--grid 40` 下同样是旧实现漏、新实现全弹）。
  - 旁证：同一份旧实现在不同跑法下漏的点数并不固定（资讯页单独跑 `--only 资讯 --negative-control` 时漏 49 点，整轮跑批里漏 194 点）。旧实现的成败取决于 SwiftUI 宿主视图当时的布局 / key 窗口 / 响应链状态，这正是“同一位置有时弹有时不弹”的成因；新实现在所有跑法下都是全弹。旧实现的漏点数量级也随版本里的界面改动而变（11-21 记录里同一份复刻在横条上漏 152/346，本版只剩 2/350），所以本次只用「同一轮里新旧两条路径逐点对照」下结论，不跨版本比绝对漏点数。
- **顺带查清「11 组抢前台」**：v1.5.20 那轮 `--right-click-self-test` 的 11 组 `active=true frontmostIsUs=false` **不是右键弹菜单造成的**。加 `--focus-trace` 跑基线（改动前）定位到翻转点：A 段（整片网格右键）之后 `active=false`，**B 段（Control+左键 = 合成 `leftMouseDown`）之后才变成 `active=true`、`keyWindow=EnergyFloatingPanel`**；整段运行里系统前台应用始终是用户那个应用。也就是说这是「进程内合成左键按下」触发 AppKit 记账的产物，与 `NSMenu.popUpContextMenu` 无关。修复后 B 段被窗口层先一步拦走、不再下发，翻转只剩 C（纯左键）与 G（旧路由反例），自测每段派发后立刻 `NSApp.deactivate()` 还原并打印「哪一段翻转过」，11 组假失败消失。硬失败判据仍是 `frontmostIsUs`、以及每组开头的 `active` —— 真有代码去抢焦点照样会红。
- `scripts/test-mini-interaction.sh` 通过（退出码 0），含 `PASS AppKit mouse account` ×5、`PASS AppKit drag does not navigate`、`PASS AppKit night watch toggle`、`PASS AX Press account` ×5，确认左键点按与拖动没有被这次改动带偏；日志里若干 `UNVERIFIED actual Space key …` 是既有环境限制（11-15 / 11-16 的日志里同样有），与本次无关。
- 构建：`CODEX_PET_ENERGY_SDK=/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk`、独立 scratch path `.build-rctest`、`--disable-sandbox`、`release`，构建通过。
- **未验证（需要真人）**：① 真实鼠标在浮窗里右键 —— 自测全程用进程内合成事件、不碰光标，所以「真人右键一定弹」这一步只能由用户确认；② `NSStatusBarButton` 的 `sendAction(on:)` 掩码是否真把右键送进 action（往 `NSControl` 派发合成右键会进 AppKit 单元跟踪并卡死主线程），这一条与 1.5.19 起记录的遗留项相同。

### 版本与安装

- `Resources/Info.plist` → `1.5.21` / `110`；`CHANGELOG.md` 本条。
- **已安装（2026-11-24 21:56）**：先把 1.5.20 / 109 整包备份到 `qa/install-backup-2026-11-24-v1.5.20/`，组装 `qa/release-1.5.21/算力环.app`（二进制 sha256 `6c0bf020…`，`CFBundleBuildDate 2026-11-24`），退出 PID 881 后 `ditto` 覆盖 `~/Applications/算力环.app`，`codesign --verify --deep --strict` 通过、安装版与组装版哈希一致，`open` 后 `--cli status` 读回 `1.5.21 / 110 / 2026-11-24`，自动隐藏仍生效（7 个账户 hidden）。
- 安装后竖条又被 `visibleFrame` 钳到右上角（`x 2324→2277`、上边缘 `532→602`），已按上次口径把 `energy-rail-top-y` 与 `energy-rail-x` 写回原值并重启，`--cli status` 确认回到 `x 2324 / y_top 532`。这是既有的位置钳制行为，与本次右键改动无关。
- 本轮代码在 `.build-rctest` 构建；2026-11-24 已提交为 `01c0e65` 并推送到 `origin/main`（未打 tag）。日志在 `qa/right-click-2026-11-24/logs/`。`qa/` 与各类 `.build-*` 按 `.gitignore` 不入库，所以截图、安装备份与测试日志只在本机。日志明细：`baseline-grid18.txt` 改动前含 `--focus-trace`、`after-grid18.txt` 改动后、`after-grid40.txt`、`after-negative-control-news.txt`、`panel-menu-trigger-before-fix.txt`、`panel-menu-trigger-after-fix.txt`、`self-test.txt`、`test-mini-interaction.txt`、`check-ui-style.txt`。

## 已本机安装（2026-11-23）· 竖条只把真实低余额置顶，自动隐藏策略与磁盘偏好强制一致（v1.5.20 · 第 109 版）

需求：用户截图里贴边竖条前 7 行全是「未配 / 失败」红字，真正在意的 Codex 5% 被挤到第 8 行；同时 `energyctl status` 报 `autoHideInactiveAccounts: false`，而 `defaults read com.local.codex-pet-energy energy-auto-hide-inactive-accounts` 是 `1`，运行期策略和持久化偏好对不上，用户明确不想看见的账户仍常驻竖条。要求：① 磁盘偏好是唯一可信来源，外部改写要能被运行中的进程追上；② 拆分「低余额告警」与「读不到数」两个概念，告警色与置顶只留给真实低读数；③ 校验自动隐藏策略对全部账户来源的归属，包括有客户端却没登记 bundle id 的 ZCode / Grok Bot；④ 菜单项 tooltip 与策略同步，不再手写固定几个应用。

### 行为

- 根因一（可见性失配）：`EnergyStore.autoHideInactiveAccounts` 只在 init 里从 `UserDefaults` 读一次，之后没有任何同步机制；外部（`defaults write`、自动化脚本、另一份 App 副本）改写 `energy-auto-hide-inactive-accounts` 时内存值原地不动，`--cli status` 报的是内存值，于是出现「磁盘 1 / 内存 false」的分叉。现在新增 `EnergyStore.syncAutoHideFromDefaults()` 作为唯一同步入口，三条路径共用：① 订阅 `UserDefaults.didChangeNotification`（`object: defaults`，主队列 + `Task { @MainActor }`）；② 已有的 15 秒时钟 `tick(now:)` 兜底轮询（跨进程写入时通知不保证送达，值一定会重新读）；③ `EnergyPanelController.applyControl` 与 `makeMenu` 在构造 status / 菜单之前对齐一次。写入侧用 `isApplyingAutoHidePreference` 守卫，自己写盘触发的通知不会再绕回来重算；`setAutoHideInactiveAccounts` 改成先落盘再改内存。`deinit` 摘掉块式观察者。
- 根因二（策略归属）：`AccountVisibility.clientBundleIdentifiers` 只登记了 8 个来源，`grokbot` 没有归属——它以 `.failed` 出现时既不走「客户端没开就隐藏」这一支，就常驻竖条。本机 `/Applications/Grok Bot.app/Contents/Info.plist` 的 `CFBundleIdentifier` 是 `com.anysphere.sand`，与它自己写的 `~/Library/Application Support/Grok Bot/sand-secrets.json` 同一套命名，据此登记 `grokbot → com.anysphere.sand`，行为与 Qoder CN / Trae CN 一致：客户端开着就显示，关掉就退出 Mini 条。新增 `AccountVisibility.unmanagedProviderIDs`（`deepseek`、`zcode`）把另一支显式写出来，测试断言 `BalanceProvider.allCases` 的每个 case 都必须落在其中一支，不能再出现「加了来源忘了归属」。
- ZCode 有意**不**登记客户端：它的桌面 App 用 `dev.zcode.app` 这个 bundle id（本机 `~/Library/Preferences/dev.zcode.app.plist` 2026-11-05 仍在更新、`~/Library/HTTPStorages/dev.zcode.app` 也在），但 2026-11-23 在 `/Applications`、`~/Applications` 与 Spotlight 里都找不到这个 App；而额度只用 `~/.zcode/v2/credentials.json` + `https://zcode.z.ai` 读，桌面 App 根本不用开。登记它等于「只要不装回那个 App，ZCode 就永远从 Mini 条消失」，把还能读到的数据藏起来。所以保持 `unconfigured` 才隐藏，理由写在 `AccountVisibility.unmanagedProviderIDs` 上方，没有猜任何没验证过的 bundle id。
- 根因三（告警误判置顶）：`EnergyPanelLayout.railFlagsLowBalance` 对 `.failed` / `.unconfigured` 返回 `true`，于是这些账户既被染成告警红（`EnergyVisualStyle.railLowBalanceAccent`）又被 `railOrderedReadings` 当成「0%」置顶排到 29% 之前——截图里前 7 行全是它们。现在拆成两个概念：`railEmphasizesLowBalance` 只对 `.ok` / `.stale` 且 `percent < 30` 返回 `true`（决定红色与置顶）；`railShowsProblemState` 标出「失败 / 未配置」这个中性分组。`railOrderedReadings` 改成三段固定分组：真实告警（按百分比升序）→ 失败 / 未配置（保持传入顺序）→ 其余（保持传入顺序），保证真实告警永远在最上面，并且 `prefix(rows)` 截断时先保留告警。仍是纯函数，不改 `EnergyStore` 的排序。
- 竖条渲染同步：`SideRailView` 的 `isLow` 改接 `railEmphasizesLowBalance`，`失败 / 未配 / …` 短词一律 `.secondary` 次要色，不再用告警红。横条（`CompactAccountCell`）本来就没有告警红——只有「有读数 = `.primary`、没读数 = `.secondary`」，改成新语义后两形态一致，不存在只修竖条的偏差。
- 菜单 tooltip：`自动隐藏未打开应用的账户` 的说明改为 `AccountVisibility.autoHideMenuToolTip`，由 `BalanceProvider.allCases` + 策略本身生成（当前列出 9 个客户端绑定来源与 DeepSeek / ZCode 两个无客户端来源），来源增减时文案自动跟上，不会再出现「代码覆盖 9 个、文案只写 5 个」。
- P1（数值单位歧义）**改了文案、没改视觉**：竖条数值列固定 72 pt，`Mini.value` 下「1,729.7」实测已占 66 pt（余 4 pt 正好是预留量），再加一个「分」字（约 10 pt）必然触发 `minimumScaleFactor` 缩小甚至截断，所以不加后缀。改为在 help 与无障碍里写明口径：新增 `CompactAccountCell.railValueDescription`（`剩余 5%` / `余额 ¥15.9` / `1,729.7 积分` / `406万 tokens`），竖条 help 由 `推荐使用；状态；口径；单击打开 X` 拼成，`accessibilityValue` 原本就带单位，两处同源。
- 不改的部分：额度采集、账户排序引擎、自动隐藏的判定语义（客户端不开 / 未配置才隐藏、Codex 永不隐藏）、Mini 尺寸与行高、状态条、视频算力区、只读 CLI / HTTP / MCP 的字段（`autoHideInactiveAccounts` 字段名与位置未动，只是值现在一定等于磁盘）。

### 验证

- `CodexPetEnergy --self-test` 通过（退出码 0），新增两组断言：`checkAutoHidePreference`（外部写 `false` → 内存追上；改回 `true` → 内存追上；重复写不产生额外动作；关掉自动隐藏后隐藏集合清空）与 `checkRailAlertOrdering`（failed / unconfigured 不算告警、不进置顶；30% 不越阈值；7 个未配 / 失败 + Codex 5% 时 Codex 必须第一行；排序不丢行不重行）。
- `zsh scripts/test-mini-layout.sh`（26.5 SDK）退出码 0，含改写后的 `verifyLowBalanceContract`（新增 failed 不置顶、unconfigured 不置顶、Codex 5% 排第一、9% 越过更早的失败行、`railValueDescription` 三条口径断言）。
- `zsh scripts/test-balance.sh` 与 `zsh scripts/test-rail-video.sh` 重跑，确认既有可见性 / 数值文案契约未被破坏，日志见 `.build-rctest/logs/`。
- 构建：`CODEX_PET_ENERGY_SDK=/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk`、独立 scratch path `.build-rctest`、`--disable-sandbox`、`release`，构建通过。

### 版本与安装

- `Resources/Info.plist` → `1.5.20` / `109`；`CHANGELOG.md` 本条。
- **已安装（2026-11-23 11:12）**：先把 1.5.19 / 108 整包备份到 `qa/install-backup-2026-11-23-v1.5.19/`，组装 `qa/release-1.5.20/算力环.app`（二进制 sha256 `102314b0…`），退出 PID 906 后 `ditto` 覆盖 `~/Applications/算力环.app`，`codesign --verify --deep --strict` 通过且安装版与组装版哈希一致，`open` 后 `--cli status` 读回 `1.5.20 / 109 / 2026-11-23`。
- **安装后现场验证（真实截屏，`qa/verify-2026-11-23/`）**：竖条从 15 行降到 5 行（Codex / DeepSeek / 豆包 / WorkBuddy / Grok Bot），7 个账户进入 hidden（gemini、workbuddyintl、dumate、qwenwork、qoder、trae、zcode），界面上不再出现「未配」；Codex 4% 与 WorkBuddy（剩余 8%）占用告警红并置顶，豆包「失败」为次要色、排在告警之后再正常读数之前。窗口高度随账户数由 429 收到 247。
- **跨进程偏好同步实测**：外部 `defaults write … false` 后 3 秒内 `status` 读回 `autoHide=false / hidden=0`，写回 `true` 后 3 秒读到 `true / hidden=7`，窗口在数秒内收缩回 247（不在同一帧完成，可接受）。
- **环境性插曲（非代码回归）**：首次启动那一轮 gemini / doubao / qoder / grokbot 四个走网络的账户全部 30 秒超时；同时刻用备份的 108 启动则全部正常。重启 109 后四个账户全部恢复（Qoder 0 积分、Grok Bot 77%、豆包仍是「接口未返回额度窗口」）。判定为偶发连接卡死，未改任何网络代码；若复现需查 URLSession 连接复用。
- **位置**：安装后竖条被 `visibleFrame` 钳到右上角（`x 2324→2277`、上边缘 `532→145`）；`x` 是避开右上占位的正常保护，上边缘由主理人恢复原值（`energy-rail-top-y=908`），重启后稳定在同一位置。
- 未 commit、未 push、未打 tag。

## 已本机安装（2026-11-21）· 修掉「右键没反应」（v1.5.19 · 第 108 版）

需求：用户反馈「右键没反应」。要的效果是在浮窗里任何位置右键（或 Control+左键）都能打开与「更多」按钮同一份菜单，覆盖 Mini 横条、贴边竖条、展开页七个页签的内容区与滚动区，以及菜单栏图标；菜单栏图标左键显示 / 隐藏浮窗的行为不变。约束：不改菜单项内容、顺序与文案；不改左键点击、拖动、点按跳转、Esc 收起、浮窗显隐；不动业务功能。

### 行为

- 根因一（浮窗内）：`PanelContentView.hitTest` 原来只在左键事件（`.leftMouseDown / .leftMouseDragged / .leftMouseUp`）时把命中权收回自己，其余事件一律交还给 SwiftUI 子视图。右键落到按钮、`ScrollView`、`TimelineView` 这些被 SwiftUI 宿主视图覆盖的区域时，事件停在子视图里，`PanelContentView.rightMouseDown(with:)` 根本收不到，菜单自然不弹；只有恰好没被子视图盖住的背景缝隙才有效果，这就是「有时有、多数没有」的现场表现。现在命中判定先按事件类型走：右键按下、Control+左键按下都直接落到本视图，交给同一句 `NSMenu.popUpContextMenu(menuProvider(), ...)`；其余事件（hover、help、无障碍路由、普通左键）仍按原样交还 SwiftUI。
- 根因二（Control+左键）：`mouseDown` 里 Control+左键转右键的分支被 `isCompact() || isHeaderDragPoint(...)` 限定，展开页内容区与滚动区走不到这里。现在只要按下时带着 Control 就转 `rightMouseDown`，与浮窗形态、区域无关；普通左键的分支顺序一字未动。
- 根因三（菜单栏图标）：`NSStatusBarButton` 默认只在左键抬起时触发动作，状态项没有订阅右键，所以图标上右键什么都没发生。现在状态项订阅 `[.leftMouseUp, .rightMouseDown]`，`toggleVisibility()` 开头按事件类型分流：右键按下、Control+左键抬起都直接弹 `makeMenu()`（与「更多」同一份、同一顺序），纯左键抬起仍走原来的显示 / 隐藏逻辑。
- 事件规则单独抽成 `PanelMenuRouting.isMenuTrigger / isStatusItemMenuTrigger`（`PanelContentView.swift`），`--self-test` 可以不等菜单真的弹出来就断言这张表；新增 `PanelMenuRoutingSelfTest`，由 `SelfTest.swift` 挂载。
- 为了能在「不弹真实菜单、不动鼠标」的前提下验证，另加两个测试化接缝（`PanelEventProbe.swift`）：`PanelEventProbe.current()` 真实事件恒等于 `NSApp.currentEvent`（只有进程内合成事件才用兜底值），`PanelMenuPresenter.popUp / popUpAt` 的默认实现逐字沿用原来那两行 AppKit 调用。再加隐藏入口 `--right-click-self-test`（`main.swift`，不影响正常启动）与自测本体 `RightClickSelfTest.swift`。这三处不改用户可见行为。
- 不改的部分：菜单项内容、顺序、文案、快捷键一项未动；左键点浮窗跳转、拖动定位、Esc 收起、浮窗显隐、尺寸与形态切换逻辑未动；额度采集、建议、待命、专注、系统页、只读 CLI / HTTP / MCP 未动。

### 验证

按用户 11-22 的要求「不要动我的鼠标」，右键验证全部改成**独立测试实例的进程内合成 NSEvent**（不移动光标、不注入系统事件、不弹真实菜单、不读写用户偏好），旧的 CGEvent 注入方案已作废并移入 `tools/deprecated-real-input/`。

- 合成派发的三条前提实测过：`tools/synthetic-dispatch-probe.swift`（输出 `logs/synthetic-dispatch-probe-2026-11-22.txt`，退出码 0）—— ① `window.sendEvent(合成右键)` 会走完 `hitTest → rightMouseDown`；② AppKit 不为合成事件设置 `NSApp.currentEvent`，所以生产代码写法不变、自测靠 `PanelEventProbe` 兜底；③ `orderOut` 的窗口只剩 `hitTest`、处理器不再被调用，所以自测用「alpha=0 + 屏幕外」而不是隐藏窗口。
- 全量自测（`qa/right-click-2026-11-21/tools/right-click-selftest.sh`，11 组形态 / 页面 × 网格 18，含负向对照）：**3959 个采样点全部弹出（3959/3959），退出码 0**，日志 `after/selftest-grid18-202547.txt`。每组另含：Control+左键 53~54 点全弹；纯左键 35~36 点零误弹；左键命中路由与「无事件」时 0 点差异；右键 / Control+左键 / 「更多」 / 状态栏四路菜单指纹 46 行逐项一致（同一个 `makeMenu()`）。
- 负向对照：逐行复刻修复前那份路由的 `BaselinePanelContentView` 在同一批点上跑 —— 横条 152/346 点弹不出、竖条 99/346、展开页 20/363（资讯页 192/363）、Control+左键横条 0/54，证明这套自测真能判出问题，不是空跑。
- 状态栏分支：判定层实测「右键按下 = 弹菜单、Control+左键抬起 = 弹菜单、纯左键抬起 / 按下 = 不弹」，实际弹出记录 2 次；纯左键显隐回归 `true → false → true` 且期间零误弹。**唯一没进程内验证的一环**：`NSStatusBarButton` 的 `sendAction(on:)` 掩码是否真把右键送进 action —— 往 NSControl 派发合成右键会进 AppKit 单元跟踪并卡死主线程（实测超时），掩码也没有可读回的 getter（探针 `tools/control-action-mask-probe.swift` 留档但故意不运行）。这一条需要用户在菜单栏图标上真鼠标右键一次确认。
- 零打扰取证：测试实例用独立 bundle id `com.local.codex-pet-energy.rctest` 与独立偏好域；自测进程用 `.prohibited` 启动策略（AppKit 不允许本进程成为活动应用），全程 `App 活跃=false`、系统前台应用不变、本进程在菜单栏层 0 个在屏窗口、测试窗口在屏幕外；跑前跑后用户版 `energyctl status` 完全一致（pid 969 / v1.5.19 / 108 / rail compact / x=2352 y=487）。
- 自测自身的两处假阳性已修（11-22）：① D 段末尾残留一句无条件 `failures.append`，导致打印 ✅ 却整组判失败（00:15 那轮 32 组失败大部分来自这里）；② 焦点断言过严，把进程内 `keyWindow` / `isActive` 变化当成抢了用户焦点。另外 00:15 那轮「今日用量」起 7 组 0/363 的假失败根因是只派发「按下」不派发「抬起」，AppKit 把窗口卡在按键未放开状态，现在右键按一整击派发、左键按下后补角点抬起，负向对照 11 组全部有效。现场日志保留在 `after/selftest-grid18-200132.txt`、`after/selftest-grid18-201539.txt`。
- `CodexPetEnergy --self-test` 通过（退出码 0，含新增的 panel-menu-routing 断言）：`logs/self-test-final-2026-11-22.log`；`zsh scripts/check-ui-style.sh` 通过：`logs/check-ui-style-final-2026-11-22.log`；`test-mini-interaction.sh`、`test-dashboard-layout.sh`、`test-rail-video.sh`、`test-system.sh` 用最新源码重跑，结果见 `logs/test-*-2026-11-22.log`。
- 既有遗留：`scripts/test-mini-layout.sh` 仍在 `Account column width must stay fixed in full` 处以 133 中止，与第 104 / 106 版记录的横条列宽像素对齐旧失败完全相同，本版未修、未放宽阈值。

### 版本与安装

- `Resources/Info.plist` → `1.5.19` / `108`；README「当前运行」与本文同步；`docs/使用说明.md` 的操作表补上「浮窗任意位置右键 / Control+左键打开同一份菜单」和「菜单栏图标右键打开菜单」两行，待命方式的正确入口仍在「更多 → 待命方式」（点 Mini 条待命行只是 3 秒内两次确认开关，不弹出待命方式菜单）。
- 装前把 1.5.19 / 107 整包备份到 `qa/install-backup-2026-11-21-v1.5.19/`，`scripts/install-app.sh` 装到 `~/Applications/算力环.app` 并启动，`energyctl status` 读回 v1.5.19 / build 108。
- 11-22 补的测试化改造与自测入口**没有再装一次**（用户当时在干活）。已安装的 108 里有 `PanelMenuRouting`（右键路由修复本体），但没有 `PanelEventProbe` / `PanelMenuPresenter` / `--right-click-self-test` / 静默切页钩子 —— 这些只服务可测性与自测，不改用户可见行为；取证与说明见 `qa/right-click-2026-11-21/logs/installed-108-vs-final-source.txt`。用户空闲时用 `zsh scripts/install-app.sh && open ~/Applications/算力环.app` 对齐即可，构建号是否递增到 109 待定。
- 未 commit、未 push、未打 tag。

## 已本机安装（2026-11-17）· 展开页新增只读「系统」页（v1.5.19 · 第 107 版）

需求：算力环只显示账户额度，看不出「这台机器现在到底在忙什么」。参照同类菜单栏监控工具，补一个只读的本机系统页：CPU、内存、磁盘、网络、热状态、进程能耗，以及按应用归并的占用排行。三条硬口径先定死：只读（不联网、不调 shell、不落盘、不需要 root）、不伪造数据（读不到就显示「—」，macOS 不给摄氏度就只写热压等级）、不泄露身份（不显示进程路径、PID、UID、用户名、硬件序列号）。

### 行为

- 展开页新增一级页签「系统」，顺序在「趋势」与「省钱灯」之间，共七栏：总览、账户、用量、趋势、系统、省钱灯、情报。窗口尺寸沿用展开页统一的 420×540，内容走 ScrollView，第一屏可见 CPU / 内存 / 磁盘 / 网络四张卡。
- 六张指标卡：CPU（使用率 + 核心数 + 1 分钟负载）、内存（已用 / 总量 + 百分比条）、磁盘（根卷已用 / 总量，按 `f_bavail` 口径）、网络（下行主值 + 上行副值）、热压等级、可读进程合计能耗。进度条全部灰阶，不引入新色相。
- 热状态显示 macOS `ProcessInfo.thermalState` 的等级（正常 / 偏热 / 较热 / 过热），卡片内注明「macOS 仅提供热压等级，不显示摄氏度」，并同时显示低电量模式是否开启。不调用 SMC、IOHID 一类私有接口去凑温度数字。
- 能耗只显示「进程能耗（可读进程合计）」，由 `proc_pid_rusage(RUSAGE_INFO_V6).ri_energy_nj` 的区间增量折算成瓦；读不到显示「—」，不补 0，并注明「读不到能量计数器的进程不计入」。
- 「占用最高的应用」卡按最外层 `.app` 归并进程（Helper、XPC Service、Frameworks 里的 `.app` 都并进同一个应用），行内只有应用名、进程数与当前指标值；CPU / 内存 / 能耗三个排序键用分段选择器切换，快照里存的是三维各自 Top 5 的并集，切换排序不重新采样。
- 采样节奏：只在系统页可见时每 2 秒一次；首轮只建基线，0.5 秒后补第一个真读数。切走页签、隐藏浮窗、App 整体隐藏、退出应用都会停表并丢弃基线；`startsTimers == false` 的自检与演示路径绝不启动真实采样。离开页面保留上次读数，回来继续。
- 入口三处：展开页「系统」页签、状态栏「更多 → 打开系统监测」、`energyctl show system`。系统页的刷新只重读本机计数，不顺带打视频算力接口（`EnergyRefreshRequest.isSystemOnly`）。
- 数据源全部是本机公开接口：`host_processor_info`、`host_statistics64` + `host_page_size`、`statfs`、`getifaddrs`（排除 lo0）、`proc_listpids` + `proc_pid_rusage`、`getloadavg`、`IOPSCopyPowerSourcesInfo` 系列（只读供电来源 / 容量 / 是否充电四个键）。进程路径与 `proc_name` 只在内存里用于派生显示名，派生结果之外不保留、不进快照、不打日志。
- 缺值与异常口径：首次采样、睡眠唤醒后的间隔异常（elapsed ≤ 0 或 > 10 秒）、核心数变化都重建基线而不是给速率；32 位网卡计数器回绕按一次 wrap 修正，计数器被清零导致的荒谬速率直接丢弃；PID 复用由 `ri_proc_start_abstime` 识别，能量计数器回退的进程这一轮不计能耗。任一维度失败只让那一格显示「—」，并在页脚给一句「有 N 项读数本机暂时取不到」，整页不空白。
- 为放下第七个页签，页签字号按真实字体实测收到 11 pt、图标间距 3 pt（`CompactTabLabelStyle`）：420 pt 面板里每格预算 (380 − 12 − 6) / 7 = 51.7 pt，最长的一页实测 50 pt，留 1.7 pt 余量。不用 `minimumScaleFactor` 静默缩字。
- 不改的部分：Mini 横条与贴边竖条不显示系统指标；账户额度语义、建议、排序、自动隐藏、刷新节奏、只读 HTTP API / MCP schema、待命与专注功能一字未动。

### 验证

- 新增 `scripts/test-system.sh`：`SystemMetricsSelfTest` 覆盖 CPU tick 差值与核心数变化、内存公式的钳位、磁盘 `total − free`、网络回绕与清零、能耗差值与 PID 复用、按 `.app` 归并、三维 Top 5 并集与稳定排序、缺值格式化、脱敏（不含路径 / PID / 用户名，热压文案不含度数符号）；实机冒烟测试断言读数在合法区间、标签不含路径形状。两条 PASS。
- `CodexPetEnergy --self-test` 新增 `SystemMetricsSelfTest.check` 与系统页接线断言：模式与页签映射、`forPage(.system)` 只有 `system = true`、`isSystemOnly`、420×540、`startsTimers == false` 时 `setMode(.system)` 不启动采样、离开页面保留上次读数；`ControlSelfTest` 补 `show system` 正向与多余参数反向断言。全部通过。
- `zsh scripts/check-ui-style.sh` 通过（页签字号改动未引入新色相，系统页文本全部走 `EnergyTypography` 角色）。
- `zsh scripts/test-dashboard-layout.sh` 通过：`Tests/DashboardSnapshots.swift` 的模式列表加入 `.system`，深浅两外观 × 四场景渲染，演示快照只用通用应用名与合成数值；七页签在 420 pt 下无截断。
- 安装后现场核对见 `qa/system-monitor-2026-11-17/`（构建与测试输出、系统页深浅色截图、三个排序键截图、采样暂停 / 恢复记录、本机占用测量与脱敏检查结论）。

## 已本机安装（2026-11-16）· 贴边竖条数值全部改为完整数字（v1.5.18 · 第 106 版）

需求：上一版把视频算力放进竖条时，为了让 56 pt 数值列装得下，积分被压成 `35.0K` / `6.3K`。缩写与总览页视频卡、鼠标提示里的精确积分是两个口径，用户看到的是「约数」，也无法确认数字有没有读错。用户口径是「直接数字，不要k」，覆盖整条侧边条，不只是视频两行：第 105 版先改了视频两行，第 106 版把账户行的积分也改成完整数字，同一候选内完成，不另起版本号。

### 行为

- 竖条视频平台行的数值改为完整积分：`35,048`、`6,330`、`1,234,567` 都按 `EnergyTypography.Mini.value`（17 pt）原字号显示，不做 K / M 缩写；小数仍按既有口径只保留 1 位（`1,729.7`）。
- 数值口径三处合一：行上的数、help 里的「当前积分 …」、总览页视频卡的积分都走同一个 `VideoComputeText.points(_:)`，不再存在第二套格式化函数。
- `VideoComputeText.compactPoints(_:)` 随之删除，无残留调用点。
- 三态与缺值规则一字未改：loading「…」、failed「失败」、unconfigured「未配」、读不到数值「—」，任何情况都不补 0；stale 仍显示上次读数并用次要色。
- 为装下完整数字，新增竖条视频行专用常量 `EnergyPanelLayout.railVideoValueWidth = 92`；账户行用 `railValueWidth`，两列都右对齐到同一条 `railContentInset`（10 pt）边线，168 pt 宽度与行高公式都不变。
- 92 pt 而非工单举例的 68 pt，也不是先试的 88 pt：用 `NSHostingView` 按 `Mini.value`（17 pt rounded semibold + 等宽数字）实测 `6,330` 50 pt、`33,974` / `35,048` 61 pt、`1,729.7` 66 pt、`1,234,567` 88 pt（`qa/rail-full-number-2026-11-16/logs/measured-widths.txt`）。68 pt 连七位积分的前四位都装不下，只能靠 `minimumScaleFactor` 缩字号；88 pt 恰好等于七位带逗号的实测宽度，余量为零。取 92 pt 留 4 pt 余量，剩下的名字预算 148 − 92 − 6 = 50 pt，实测「小云雀」29 pt、「LibTV」26 pt 都装得下。
- 账户行（WorkBuddy / WorkBuddy AI / 百度搭子）的积分同样写完整数字：`1729.72 → 1,729.7`，带千分位逗号、固定 1 位小数，不再出现 `1.7K`。取值收在新建的纯函数 `CompactAccountCell.railValue(for:)` 里，只被侧边条调用；横条（bar）继续用共享的 `formattedValue(for:isDense:)`，窄行仍给 `1.7K`，一行代码都没改到横条。
- 账户行其余口径逐字不变：DeepSeek 的 ¥ 金额、百分比窗口、千问办公 / Qoder CN / Trae CN 的既有写法都沿用共享格式化结果；只有共享结果给出 K / M 缩写时（DeepSeek 余额 ≥ 1000 的极端情况），侧边条才把它还原成同值的完整数字（`123K → 123,456.8`）。三态短词仍是「失败 / 未配 / …」，不补数字。
- 账户行数值列从 56 pt 加宽到 72 pt（`railValueWidth`），是「名字不截断」与「数字不缩小」的交集：实测 `1,729.7` 66 pt，加 4 pt 余量要 70；名字预算 = 148 − 数值列 − 6，最长的「WorkBuddy AI」实测 66 pt，加 4 pt 余量要 70 ⇒ 数值列上限 72。取 72 时两件事同时成立（66 + 6 ≤ 72、66 + 4 = 70 ≤ 70），再宽就要吃掉账户名的余量——工单要求不挤掉名字，所以不加到视频行的 92 pt。
- 竖条尺寸与布局公式不变：宽仍 168 pt，六账户 + 两视频行高度仍 9 + 26×6 + 16 + 26×2 + 20 + 20 = 273 pt；屏高截断规则不变（先砍账户行，视频区保持完整）。
- 不改的部分：总览页视频卡、横条（bar）形态与窄行缩写、CLI / HTTP / MCP 输出、视频与账户的采集刷新节奏、账户额度语义与建议、排序与自动隐藏、只读 API schema、鼠标提示与 VoiceOver 用的原始读数。

### 验证

- `Tests/VideoComputeTests.swift` 的 `testRailPresentation()`：把原 K / M 档位断言换成完整数字档位——`35,048 → 35,048`、`6,330 → 6,330`、`1,234,567 → 1,234,567`、`999 → 999`、`1,729.7 → 1,729.7`、`0 → 0`、`nil → —`、`.nan → —`、stale 同样写全；三态文案、help 精确积分、脱敏（不含 token / 路径 / uid / nickname / avatar / email）与空快照兜底断言全部保留。
- `Tests/MiniLayoutSnapshots.swift` 的竖条契约：新增 `railValueWidth == 72`、`railVideoValueWidth == 92` 常量断言，并用 `NSHostingView` 按真实字体实测 `33,974` / `6,330` / `1,234,567` 落进 92 pt 数值列且各留 ≥ 4 pt 余量、`小云雀` / `LibTV` 落进剩余 50 pt 名字预算；宽度 168、273 pt 高度、屏高容量与横条尺寸回归断言不变。
- 新增 `verifyRailAccountValueContract()`：账户行数值断言 `1729.72 → 1,729.7`（WorkBuddy / WorkBuddy AI / 百度搭子三个 id 各一条，`120 → 120.0`、`12345.6 → 12,345.6`、stale 保留完整数字），并逐个单位字母断言不再出现 K / M / B / T / P；DeepSeek `18.4 → 18.4`、`123456.78 → 123,456.8`、千问办公 `1989.6`、Qoder CN `373.0`、Trae CN `576.9`、百分比 `15%` 逐字不变；反向守住横条回归——`formattedValue(isDense: true)` 仍给 `1.7K`；三态仍是 `失败 / 未配 / …`。宽度侧按 `Mini.value` 实测 `1,729.7` / `1989.6` / `373.0` / `96%` / `15%` 落进 72 pt 列各留 ≥ 4 pt、`¥` 前缀与数字同列 48 pt，并对 `BalanceProvider.allCases` 全部 11 个账户名断言 `宽度 + 4 ≤ 70 pt 名字预算`。
- `zsh scripts/check-ui-style.sh` 通过；安装包二进制 `--self-test` 通过；安装后 `energyctl status` 读回 `form=rail`、`frame` 168×273、真实截图核对视频两行与 WorkBuddy 都是完整数字，整条竖条无 K / M 后缀。

### 版本与安装

- `Resources/Info.plist` → `1.5.18` / `106`（105 是本候选内「先只改视频两行」的中间安装，账户行的 `1.7K` 仍在，故同一候选补到 106，不另起 1.5.19）；`README.md`、`CHANGELOG.md`、`docs/使用说明.md`、`docs/UI设计规范.md` 的竖条数值口径改为完整数字，历史版本记录未改。
- 装前把 1.5.17 / 104 整包备份到 `qa/install-backup-2026-11-16-v1.5.17/`，`scripts/install-app.sh` 装到 `~/Applications/算力环.app` 并启动。
- 未 commit、未 push、未打 tag。
- 已知遗留：`scripts/test-mini-layout.sh` 的横条列宽像素对齐失败（`Account column width must stay fixed in full`）与上一轮相同，本轮未修；`docs/CLI.md` 竖条条目里的公式仍是加视频区之前的旧写法，本轮未改。

## 已本机安装（2026-11-15）· 贴边竖条加入固定「视频算力」区（v1.5.17 · 第 104 版）

需求：竖条（`form=rail`，宽 168 pt）此前刻意排除视频平台，LibTV 与小云雀的积分只能在总览页看到。本轮把这两个平台的积分固定排进竖条的账户行之后、DeepSeek 省钱灯行之前，点任意一行打开总览（视频卡就在页面顶部）。只改 rail 的排布，数据仍是总览那份只读快照。

### 行为

- 竖条新增 16 pt 标题行（`play.rectangle` + 「视频算力」 + 右侧箭头）与每平台一行 26 pt，顺序固定 LibTV、小云雀；数值列仍用 `railValueWidth = 56` 的固定预算。
- 积分按 K / M 压缩：`35,048 → 35.0K`、`6,330 → 6.3K`，1,000 以下沿用 `VideoComputeText.points` 的分组写法（`999 → 999`）。新增纯函数 `VideoComputeText.compactPoints(_:)`；缺数值一律「—」，不填 0。
- 三态沿用账户行那套规则：ok / stale 显示积分（stale 用次要色，help 与无障碍里写明「旧数据」），loading 显示「…」，failed 显示「失败」，unconfigured 显示「未配」。
- 标题行与平台行点击都是 `store.activate(.page(.balance))`；help 文案含「视频算力」、精确积分、到期时间与下次 / 预计更新时间（缺字段就省略那一段），并说明「单击查看总览」。
- 视频区固定显示，与 `compactBalanceReadings`、`autoHideInactiveAccounts`、`hiddenBalanceIDs`、使用建议排序完全无关，也不进账户显隐菜单；不新增 `EnergyPanelMode`，页签与横条（bar）形态一律不变。
- 快照里还没有平台时用 `VideoPlatformReading.loading` 两条占位（`VideoComputeSnapshot.railReadings`），保证首帧窗口高度与内容一致；平台条数变化按实际数量渲染。

### 布局

- `EnergyPanelLayout` 新增 `railVideoHeaderHeight = 16`、`railVideoRowHeight = 26` 与 `railVideoHeight(_:)`；`railHeight(rows:videoRows:)`、`railSize(rows:videoRows:)`、`railRowCapacity(screenHeight:videoRows:)` 都带 `videoRows: 0` 默认值，旧签名逐位保持旧公式。
- 新公式：`9 + 26 × 账户行 + (视频行数 > 0 ? 16 + 26 × 视频行 : 0) + 20 + 20`。屏高不够时先扣视频区再算账户行容量，视频区优先保留。
- `EnergyStore` 新增 `railVideoReadings` / `railVideoRows`，控制器与视图共用这一个来源，避免窗口高度与内容不一致。
- `EnergyPanelView` 的 `railRowCapacity` 闭包改为接收 `videoRows`；`EnergyPanelController` 的 `railSize()` / `railRowCapacity(videoRows:)` 传入 `store.railVideoRows`，并把 `store.$videoCompute` 合并进原来的账户观察者（`CombineLatest3`）：只有平台**行数**变化才 `resizeRail`，积分数值刷新不重排窗口；上边缘固定、贴边吸附与位置持久化逻辑不变。

### 测试

- `Tests/MiniLayoutSnapshots.swift`：rail 契约新增视频区断言——`railVideoHeight(2) = 68`、0–16 行的新公式逐位核对、默认参数等于旧公式、`railRowCapacity(900, videoRows: 2) = 30`、`(200, 2) = 3`、`(117, 2) = 1`、6 账户 + 2 视频行 = 273 pt、宽度仍 168。
- 新增 `scripts/test-rail-video.sh`（走 `--rail-only` 入口）：既有的横条列宽断言 `Tests/MiniLayoutSnapshots.swift:178`「Account column width must stay fixed in full」用 `precondition` 中止进程，会让整包 mini-layout 跑不到后面的 rail 契约，所以本轮单独留一个可复现入口。该失败与本轮改动无关，未修改、未放宽阈值。
- `Tests/VideoComputeTests.swift` 新增 `testRailPresentation()`：`compactPoints` 六个档位、短标题、三态文本、stale 标「旧数据」、缺数值不填 0、help 文案含精确积分与到期 / 预计更新且带推断来源标注、文案出口脱敏（路径与 `token=` 形状都不出现）、空快照兜底成两条 loading 占位且顺序固定。
- `scripts/check-ui-style.sh` 通过：新行只用 `EnergyTypography.Mini.*` 与 `EnergyVisualStyle` 既有 token，没有新增字号或颜色。

### 数据与隐私

- 不新增任何网络请求：视频区只读 `store.videoCompute` 这份已有快照，`lastAttemptAt` / `generatedAt` 在展示期间不变；刷新节奏、`/video` 的 `schemaVersion: 2` 与字段全部原样。
- 不输出 Cookie、token、uid、昵称、邮箱、本机绝对路径；help 与无障碍文本走 `VideoComputeText.sanitize`。
- 不调用生成、购买、领取、加速、付费下载接口，不扣积分。

### 版本与安装

- `Resources/Info.plist` → `1.5.17` / `104`；`README.md`、`docs/使用说明.md`、`docs/UI设计规范.md` 同步竖条口径与布局公式。
- `scripts/install-app.sh` 装到 `~/Applications/算力环.app`（装前把 1.5.16 / 103 整包备份到 `qa/install-backup-2026-11-15-v1.5.16/`），`energyctl status` 读回 `1.5.17 / 104`。
- 未 commit、未 push、未打 tag；上一轮遗留而未接入的 `VideoComputeReminder.swift` / `ComputeReminderPanel.swift` 原样保留（仅随整包编译，无任何调用点）。

## 已本机安装（2026-11-15）· 视频算力第二平台换成小云雀 + 到期 / 预计更新秒级倒计时（v1.5.16 · 第 103 版）

现场问题：视频算力卡片的第二个平台原先读的是它本机缓存文件，字段不稳定、没有官方价目，积分与「还能生成多少分钟」都给不出来；同时卡片上的到期 / 更新日期只有整天粒度的文案，看不出还剩几小时几分钟。本轮按工单把它换成小云雀（`xyq.jianying.com`）官方只读接口，并把两个日期改成秒级倒计时。

### 小云雀只读数据源（`XiaoyunqueVideoComputeClient.swift` + `XiaoyunqueVideoComputeParsing.swift`）

- 登录态复用本机小云雀客户端的 Cookie 库（`~/Library/Application Support/小云雀/Cookies`，SQLite 表 `cookies`）。读取方式与豆包 / Cursor 同一套先例：把数据库连同 `-wal` / `-shm` 复制到临时目录，以 `SQLITE_OPEN_READONLY` 打开副本，`defer` 删除副本，**原库绝不写回**；只取 `host_key LIKE '%jianying.com%'` 的 `name` / `value` 两列拼 Cookie 头。会话用 `URLSession` ephemeral 配置，`httpShouldSetCookies = false`、`httpCookieStorage = nil`、`acceptHTTPCookiePolicy = .never`，Cookie 只在内存里活一次刷新，不落盘、不持久化、不共享。
- uid、昵称、头像、邮箱、`account-profiles.json` 等账户字段一律不读、不解码、不输出；本机绝对路径、Cookie、token 也不进任何文案与 JSON（`VideoComputeModels.sanitize` 的凭据标记补了 `cookie=` / `sessionid=` 这类形状）。
- 三个官方只读 POST，全部带同一组签名头，不调用生成 / 购买 / 领取 / 加速 / 付费下载接口，不扣积分：
  - `/commerce/v1/benefits/user_credit` → `vip_credit` + `gift_credit` + `purchase_credit`（`ret` 里的数字可能是字符串，统一走 `number(in:)`），可用积分是三者之和；缺任一分量就判「未知」，不用 0 补齐。
  - `/commerce/v3/resource/benefit_metadata` → `query_list` 四个 resource（`cc_biz_video_agent_seedance25_480p`、`cc_biz_video_agent_wan3_480p/720p/1080p`），解析 `data.metadata_list[].benefits_pay_strategy[]` 的 `benefit_type` + `credit_strategy.credit_pricing_info.credit_unit_price` 得每秒积分，再按 `6330 ÷ 单价 ÷ 60` 折算四档可生成分钟数；`credit_pricing_info` 嵌套或摊平在策略层都读得到，0 价与非法价不算价目。
  - `/commerce/v1/benefits/user_credit_history`（`{"cursor":"","count":20,"need_with_hold":true}`）→ `data.records[]` 里的月度订阅发放（`history_type == 1` 且 `trade_source == "VIP_GIFT"` 且 `title` 含「订阅积分」且 `amount > 0`），下次更新 = 最新一笔 +1 自然月（Asia/Shanghai）。攒够两笔即停，最多 8 页、每页 20 条、页间 `sleep 0.25`；不足两笔只标「样本不足」，不给预计日期。
- 签名头按官方算法现算：`sign = md5("9e2c|" + 路径末 7 字符 + "|7|5.8.0|" + epoch 秒 + "||11ac")` 小写十六进制，配 `appid` / `Appid` / `pf` / `appvr` / `entrance-from` / `sign-ver` / `tdid` / `device-time` / `Referer` / `Origin` / Chrome/140 UA；用 `CryptoKit.Insecure.MD5`，样例 `/commerce/v1/benefits/user_credit` + `1794649476` → `1d744880dc0be73cdc3b667dda89793b` 钉进回归。签名实现放在解析文件里（客户端文件链 SQLite，不参与 fixture 回归编译）。
- 失败口径：HTTP 401 / 403 →「小云雀登录已失效，请重新登录」；`ret == 1014` →「小云雀服务忙，请稍后重试（ret=1014）」；本机没有 Cookie 库或没有 `jianying.com` Cookie → `unconfigured`「未检测到小云雀本机登录数据，请先在小云雀客户端登录」；库打不开 / 表结构不对 → `failed`「小云雀本机登录数据无法读取」。瞬时网络错误（超时、连接中断）退避 1.5 秒重试一次，业务失败不重试；积分接口失败才让整个平台 `failed`，价目或流水失败只把对应行写成「价目读取失败」/「更新日期未知」，读数照给。

### 秒级倒计时（不改时钟、不加请求）

- `VideoComputeCard` 自带一个 `TimelineView(.periodic(from: .now, by: 1))`，每秒只重算卡片内已有数据的字符串，不触发任何接口请求，也不动 `EnergyStore.clockTimer`（仍 15 秒）与视频监控的 5 分钟周期；因此 Mini 条、其他页面与 `energyctl` 的节奏完全没变。
- 两个平台的倒计时行统一由 `timelineLines(_:now:)` 产出：LibTV 是「积分到期」+「额度更新」（官方 `nextResetTime`，不是推断值），小云雀是「预计更新」并带「按近两月发放推断」。时间格式 `yyyy-MM-dd HH:mm:ss`，倒数 `剩 X天 HH:MM:SS`，已过期显示「已过期 HH:MM:SS」，秒级走字。
- 24 小时内（含已过期）用红、更远用橙，作为单色体系的两个刻意例外，新增 `EnergyVisualStyle.expiryUrgent` / `expiryApproaching` 两个 token（过 `check-ui-style.sh`），并且永远与文案同行、不只靠颜色表意；过期读数（stale）统一降为次要色，不再假装紧急。
- 窄形态防裁切：报价行的模型名与分钟数改成 `lineLimit(2)` + `fixedSize(horizontal: false, vertical: true)`，420 pt 宽度下「Seedance 2.5 Draft 480P」不再被截成一行省略号。

### 只读字段变化（schema 2，三条通道同源）

- `energyctl video` / `GET /video` / MCP `get_video_compute` 的 `schemaVersion` 由 1 升到 2：平台 id `libtv` + `xiaoyunque`；报价 id 加平台前缀（`libtv-seedance-2.5-480p`、`xiaoyunque-seedance-2.5-draft-480p`、`xiaoyunque-wan-3.0-480p` 等），`modelID` 换成官方请求用的模型名（`star-video2.5-draft`、`Seedance_2.5_draft`、`wan3.0`），`resolution` 保留。
- `balance` 新增 `nextUpdateAt` / `updateText` / `updateCountdownText` / `updateIsEstimated`，平台级同步这三项；`estimated` 为真时表格里必须出现「预计」。LibTV 的 `nextResetAt` 继续按官方值写 `nextUpdateAt` 且 `updateIsEstimated = false`。
- 删掉 `localBalance` / `running` / `lastSyncedAt`：小云雀没有可对应的本机钱包，旧第二平台的 `*_running` / `local_usable_credits` 也一起退出，不再被任何字段或文案引用。`docs/API.md`、`docs/CLI.md` 的响应示例同步改写。
- 视频平台仍然完全独立：不进 `BalanceProvider.allCases`、`allBalanceReadings` / `allQuotaReadings`、换号建议、`creditsIDs` / `QuotaSemantics`、Mini 紧凑栏；渲染只依赖 `store.videoCompute` 快照，不依赖 `clockNow` / `refreshInterval`。
- 旧第二平台的客户端文件走可恢复路径移出编译：原 `Sources/CodexPetEnergy/` 下那份整文件 `mv` 到 `qa/removed-beef-tv-2026-11-15/`（未 `rm`，随时可取回）；全仓门禁 `grep -ri` 旧平台名在 `Sources` / `Tests` / `scripts` / `docs` / `Resources` / `README.md` / `CHANGELOG.md` 已为空（本文按工单要求也不出现该名称，只描述为「旧第二平台」）。

### 现场修出来的真 bug：draft 价被标准档覆盖

- 首次现场读取里，小云雀 Seedance 行给出 12 积分/秒（8.8 分钟），与官方页面上的 draft 档 9 积分/秒（11.7 分钟）不符，Wan 三档 7 / 14 / 33 全对。定位到价目索引的兜底太宽：旧 `priceKeys` 在「资源 + 权益类型」键落空后，会退去查**裸资源 id**，而 `benefit_metadata` 会在查询资源 `cc_biz_video_agent_seedance25_480p` 上返回唯一一条 12 积分的档位，于是标准档的价被安到了 draft 行——一个看着合理、实际错误的数字。
- 修正为按精确度排序、宁缺勿滥：声明了 `benefitType` 的组合只认「资源 + 权益」→ 官方点名给这一行的资源 id（`ownResourceIDs`，draft 档是 `cc_biz_video_agent_seedance25_draft_480p`）→ 全表唯一的裸权益类型；**绝不退到查询用的裸资源 id**。没声明权益类型的组合（Wan 三档各只有一个价）才按资源 id 匹配。匹配不到就是 nil，行内显示「价目读取失败」，不拿别的档位的价凑数。
- 回归新增三组断言：同资源只给别的档位价时 draft 行判失败（不出现 12）、draft 价挂在点名资源 id 上时按裸 id 取到 9、两套资源同时出现时四项仍是 9 / 7 / 14 / 33。修完现场复跑，小云雀四档读回 9 / 7 / 14 / 33 → 11.7 / 15.1 / 7.5 / 3.2，预计更新 2026-12-14 17:44:36。

### 测试

- `Tests/VideoComputeTests.swift` 重写为 16 组、224 条断言：小云雀积分三分量与缺分量、价目四种取值形态与 0 价、流水筛选与翻页游标、预计更新的 +1 自然月与「只有一笔 / 没有发放记录」两种未知、签名样例与规范串逐字钉死、四档分钟数、倒计时四种文案、schema 2 与递归脱敏、LibTV 原有口径与 5 秒样本折算、目录与 loading 顺序。`scripts/test-video-compute.sh` 的编译清单换成解析文件（不链 SQLite）。
- `ReadOnlyTransportSelfTest.swift` 视频段换成 LibTV + 小云雀 fixture，断言数由上一轮的 75 条增至 86 条（`grep -o "expect(" | wc -l` 实测；上一轮条目里的 75 条是当时计数，不改写历史）：平台 id 顺序 `["libtv","xiaoyunque"]`、LibTV 35,336 与小云雀 6,330 积分、`updateIsEstimated == true`、`nextUpdateAt == 1797241476`、小云雀 `state == ok`、脱敏后无凭据与本机路径（四档单价与分钟数的换算断言在 `Tests/VideoComputeTests.swift`）。
- `scripts/test-api.sh` / `scripts/test-mcp.sh` 视频段按 schema 2 核对：`["libtv","xiaoyunque"]`、不再出现 `localBalance` / `running`、`ok` 平台必须有积分、`loading` / `unconfigured` / `failed` 不许伪造积分、`balance` 必带 `nextUpdateAt` / `updateText` / `updateIsEstimated` / `updateCountdownText`；泄漏标记补 `usertoken` / `nickname` / `avatar` / `uid=` / `sessionid=`。

### 文档与版本

- `README.md`：功能节的「视频算力」条目、数据来源、隐私段重写为 LibTV + 小云雀只读口径；当前运行版本、版本链与更新日志表格加 v1.5.16 / 103 / 2026-11-15。`docs/使用说明.md` 同步。
- `docs/API.md` / `docs/CLI.md`：视频字段表、示例响应、`schemaVersion: 2` 与「预计」标注说明；`Resources/Info.plist` → `1.5.16` / `103`。

### 验证

- `zsh scripts/test-video-compute.sh` → `Video compute tests passed`（16 组、224 条）。
- `CODEX_PET_ENERGY_SDK=/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk scripts/build-app.sh` → `build exit=0`；安装包内 `--self-test` 通过；`zsh scripts/check-ui-style.sh` 通过。
- `scripts/install-app.sh` 装到 `~/Applications/算力环.app`（装前把 1.5.15 / 102 备份到 `qa/install-backup-2026-11-15-v1.5.15`），`energyctl status` 读回 `1.5.16 / 103 / 2026-11-15`。
- `./scripts/energyctl video` 现场：LibTV `ok` 35,336 积分、29.4 / 147.2 / 73.6 / 36.8 分钟、到期 2026-11-19 23:59:59；小云雀 `ok` 6,330 积分、11.7 / 15.1 / 7.5 / 3.2 分钟、预计更新 2026-12-14 17:44:36（`updateIsEstimated: true`）；倒计时逐秒走字，卡片本身不产生新请求。原始响应与证据见 `qa/video-compute-xiaoyunque-2026-11-15/`。

### 已知限制

- 未 commit / push / 打 tag；视频平台仍只在本机 release 安装，未公开发布。
- 「下次更新」是按近两笔订阅发放 +1 自然月推断，卡片与 JSON 都标「预计」，不代表小云雀官方承诺；发放记录不足两笔时只显示「更新日期未知」。
- 分钟数按每秒积分单价折算，不含参考视频 / 音频等附加消耗；价目缺字段时该行显示「价目读取失败」，不给近似值。
- 小云雀未安装或未登录时整个平台判 `unconfigured`，只影响视频卡片这一块；Cookie 库被独占锁定或结构变化时报「无法读取」而不是猜值。
- 逐秒刷新只重算已缓存快照的文本；到 5 分钟周期才重新取数，因此倒计时显示的是「按上次读数的时刻倒数」，与官方页面可能有秒级偏差。
- 本轮只动视频算力相关面、Mini 条与账户页的既有行为未改；界面尺寸仍按现有六档缩放，420 pt 下报价行按两行换行处理。

## 已本机安装（2026-11-14）· 额度语义四类分开、跨账户调度修正与只读本机接口（v1.5.15 · 第 102 版）

现场问题：`energyctl status` 与 Mini 建议把 DeepSeek（余额 ¥18.37）当成「已用 0% / 余量 100%」的账户推荐为「建议改用」的备选，而同一份 `levels` 又把它标成「偏紧」；Qoder（1,661 积分）、Trae（1,750.7 积分）同理。根因在 `headroom` 只按各账户「最紧窗口的已用百分比」排序，而余额与积分账户没有窗口，`windows: []` 天然留下 0，于是永远排在最宽松的一端。第二个根因：节奏（pace）判断写死 5 小时窗口，7 天周额度被按 5 小时折算，「5 小时窗口正常耗尽」也会触发「换账户」建议。

### 口径修正（不改视觉、不改账户列表、不新增账户）

- 新增 `QuotaSemantics.swift`：账户额度语义分四类 `percentWindow` / `cashBalance` / `credits` / `unavailable`，登记表按 id 命中（`cashBalanceIDs` = deepseek；`creditsIDs` = workbuddy / workbuddyintl / dumate / qwenwork / qoder / trae），命中不了再按数据形态兜底，绝不默认成「已用 0%」。豆包的 `INC-` 活动赠送池与 `ENT-` 企业池是独立池子，不代表个人配额，不进节奏判断与跨账户比较。
- `QuotaForecast.swift`：`QuotaMetric` 四类分别建模，`isCrossAccountComparable` 只有 `.windows` 为 true；`headroom` 与 `constraints` 的候选池只收百分比窗口账户，余额 / 积分 / 未配置账户从数据层面就选不出来。`constrainedRemaining` / `alternativeRemaining` 取自真正触发建议的那个窗口，并同时给出 `constrainedWindowKey` / `alternativeWindowKey` / `reason`，读到的数字与文案说的是同一件事。
- 切换门槛：只有长窗口（≥ 24 小时，`QuotaForecastConfig.longWindowMinimum`）之间才允许跨账户切换，且要求备选余量 ≥ 40%、优势 ≥ 30 个百分点、备选账户没有「重置前耗尽」的预测；短窗口（5 小时这类）耗尽只产生 `allowsCrossAccountSwitch == false` 的「等这个窗口重置」约束，不再推你去换账户。
- 窗口真实长度：`BalanceWindowReading.durationMins`（来源给的分钟数）优先，其次按标题解析（「近 7 天」→ 604800、「每周额度」→ 7 天、「每月额度」→ 30 天、「5 小时额度」→ 18000、「当前时段」不再被误当 5 小时），都推不出来返回 nil 并明确显示「窗口长度未知」。pace 用这个长度算已流逝比例，7 天窗口与 2 天窗口的同样用量会给出相反结论（回归里有这一对断言）。
- 余额账户：`BalanceHistoryStore` 落盘 `balance-history.json`（只含时间、数值、币种，730 天保留），`QuotaForecastEngine.balanceRunway` 按最小二乘给 `dailyBurn` / `runwayDays` / `sampleCount`；样本不足、跨度太短、斜率非正、读数过期、结果不为正等各给明确的 `unavailableReason`，此时只写「消耗速度无法估算」，**永远不换算成百分比余量**。文案由 `QuotaSemantics.balanceText` 统一产出，详情面板与 advisor 同一句。
- 积分账户：只给 `amount` / `valueText` / `cycleText`（至某日的计费周期），不参与调度、不显示百分比。
- 失败 / 未配置 / 已过期读数：不产生预测、不参与调度、不触发告警；`QuotaForecastUnavailable` 给机器可读原因（`noSamples` / `notConfigured` / `readFailed` / `staleReading` / `noComparableQuota`），UI 与 JSON 都渲染原因而不是 0。`UsageInsightsController` 采样时同样拒绝乱序与非法值写入余额序列。
- `UsageAdvisor`：`headline` / `recommended` 与 `levels` 严格一致——备选账户的 level 不是「充裕」就不输出「建议改用 X」；样本不足时退回原静态规则的行为保持不变。Mini 条、总览页、趋势页共用这套口径，只改了数字来源与文案，没动布局与配色。

### 只读通道（CLI / HTTP API / MCP 三条同源）

- `ReadOnlyPayloads.swift`（新增）：三条通道共用的响应构造器，字段只在这里定义一次，不会出现「面板显示 A、脚本读到 B」。统一 `ok` / `schemaVersion: 1` / `generatedAt` 信封；`text()` 截断到 200 字符并把本机路径、凭据形状的内容换成占位符；`redactedText()` 是导出正文专用的「只脱敏、不截断」口子，`archiveText()` / `archiveBody()` 负责按格式补回 CSV 的 UTF-8 BOM；`sanitized()` 递归清洗整份响应并丢掉 `token` / `api_key` / `cookie` / `authorization` / `prompt` / `command_line` 等字段名。
- `energyctl advise` / `quota` / `forecast` / `days [1..730]` / `usage json|csv`（新增只读命令）：`advise` 给 `recommended`（无建议时 `null`）+ 机器可读 `reason`（`ok` / `no-readings` / `readings-unavailable` / `readings-stale` / `no-recommendation`）+ `headroom` / `constraint` / `waitHint` / `levels` / `accounts`；`days` 只有聚合数字；`usage` 把归档正文放进响应、不写文件。参数校验与 `export` 一样严格，非法输入退出码 1。
- `energyctl status` 向后兼容：`insights` 新增 `advice`（`advise` 的精简版，去掉 `accounts` 明细）、`comparableAccountCount`，`headroom` 增加窗口 key 与 `reason`；已有字段一个都没删、没改语义。
- `energyctl api start|stop|status`（新增，`LocalAPIServer.swift`）：起停一个由 CLI 拉起的 detached 只读 HTTP 桥（`--api-serve`）。只绑 `127.0.0.1:19849`（地址写死在代码里，避开 ClaudeBar 的 19848），只接受 GET/HEAD，其它方法 405 + `Allow: GET, HEAD`，未知路径 404，`days` 非法 400，恶意请求行 400；算力环未运行时含 `/health` 在内一律 503 并带说明，不给本地猜测值。端点：`/health`、`/status`、`/advice`、`/quota`、`/forecast`、`/usage/days?days=30`、`/export/usage.json`、`/export/usage.csv`（后两个回归档正文本体，CSV 保留 UTF-8 BOM）。**默认关闭，不注册 launchd、不做后台常驻、不随应用启动**；pid / `api.json` / `api.log` 写在 `~/Library/Caches/CodexPetEnergy/api/`（目录 0700、文件 0600），`api stop` 与退出清理，状态文件被外部删除时看门狗让桥自行退出，不留孤儿监听。
- `energyctl mcp` / `CodexPetEnergy --mcp`（新增，`MCPStdioServer.swift`）：JSON-RPC 2.0 over stdio，stdout 只走协议消息、日志一律写 stderr；支持 `initialize`（协议版本 `2024-11-05`、serverInfo `compute-ring`、instructions 声明只读）、`ping`、`tools/list`、`tools/call`，通知不回响应。六个只读工具 `get_status` / `get_advice` / `get_quota` / `get_forecast` / `get_usage_days` / `export_usage`，与只读 socket 命令一一对应，没有任何改状态的工具；`inputSchema` 全部 `type: object` + `additionalProperties: false`，`days` 公布 1..730、`format` 只列 json/csv；参数非法 `-32602`，未知方法 `-32601` 并带 `data.hint`，非法 JSON `-32700`；算力环未运行时结果是 `isError: true` + 「算力环未运行，请先打开应用」；每个工具返回 `content:[{type:"text",text:JSON}]` 并尽量带 `structuredContent`。
- `api` / `mcp` 是进程级命令，绝不进 socket 请求表（否则远端脚本能让应用替它拉起服务）；`ControlSelfTest` 盯住这一点。

### 测试

- 新增 `Tests/QuotaSemanticsTests.swift` + `scripts/test-quota-semantics.sh`（纯 Foundation，9 个分组、110 余条断言调用）：账户分类与登记门槛、窗口长度推导、四类 metric 分类、余额估算的七种不可用与两种可用、余额采样规则（乱序拒绝、同刻覆盖、NaN 丢弃）、pace 按真实长度给出相反结论、可比池（余额 / 积分 / 未配置绝不进 `headroom`，DeepSeek 与 Qoder 单独构造时 `headroom == nil`）、约束排序与 key 引用、不可用原因文案。
- 新增 `ReadOnlyTransportSelfTest.swift`（挂在 `--self-test`，75 条断言）：HTTP 请求行解析（含尾斜杠、百分号编码、恶意请求行拒绝）、路由表（`/advice→advise`、CSV 走正文、days 默认 30 与越界拒绝、写操作根本不在表里、端口 19849 与只绑回环、8 个端点与无重复路径）、用真实 `UsageInsightsController` 跑出的 advise / quota / forecast / days 字段（含「余额账户不得被推荐」「`runwayDays` 样本不足时为 null」「周窗口报 7 天而不是 5 小时」）、脱敏与 JSON 线格式一致性（无建议时 `recommended` / `headroom` 是真 null；导出正文只脱敏不截断、CSV 的 BOM 按格式补回且不重复补）、MCP 工具表恰好等于只读集合。
- `ControlSelfTest.swift`：新增只读命令的 CLI 解析、IPC 独立校验（`days` 范围与 `usage` 格式在 socket 侧再校验一次）、非法参数拒绝清单、`api` / `mcp` 不得是 socket 命令、help 文本必须包含 `advise` / `api start|stop|status` / `mcp` 与 `127.0.0.1:19849`。
- 新增 `scripts/test-api.sh`（端到端，本轮现场跑 85 项检查）与 `scripts/test-mcp.sh`（58 项检查）：503 / 405 + `Allow` / 404 / 400 / 恶意请求行 / `lsof` 只回环 / 文件权限 0600 / `launchctl` 干净 / 状态目录被删后孤儿自愈 / `stop` 清理 / help 文本 / 与 CLI 同源比对 / CSV BOM / 导出正文逐字节比对 / 泄漏扫描（authorization、cookie、api_key、`/Users/`、`/Volumes/`）；MCP 侧核对全 transcript 的 jsonrpc 版本、initialize 字段、六个工具名、错误码、`structuredContent` 与 text 一致、响应条数与带 id 请求数一致、stderr 不含协议消息且只有一层 `mcp: ` 前缀。端口向系统现要空闲口，不撞 19849；应用未运行或版本不支持 `advise` 时在线段按 SKIP 不计失败（本轮装上 102 版后两段都是真跑，没有 SKIP）。
- `ReadOnlyPayloads.swift` 里三处 `x.field as Any ?? NSNull()` 改为 `x.field.map { … as Any } ?? NSNull()`：前者会把 Optional 装箱，`is NSNull` 判断在内存里不成立，序列化后也变成缺字段。`LocalAPIServer` 的 `pid` 同理。
- `.github/workflows/ci.yml`：`test-quota-semantics.sh` 加入源码回归步骤，新增「Read-only transport end-to-end tests」步骤跑 `test-api.sh` 与 `test-mcp.sh`。

### 文档与版本

- 新增 `docs/API.md`：三条通道的共同边界、开关与状态文件、端点表与字段、四类额度语义的读法、`reason` 取值、curl / `lsof` 验证命令、MCP 工具表与 Codex / Qoder 配置示例、给 AI 客户端的用法建议。
- `docs/CLI.md`：命令列表补 `advise` / `quota` / `forecast` / `days` / `usage` / `api` / `mcp`；新增「只读数据命令」「本地只读 HTTP API」「MCP（stdio）」三节；`status` 的 `insights` 字段说明更新；开头与 socket 段落改为如实说明「CLI 本身不开端口，`api` 需显式开启」。
- `docs/隐私与数据.md`：新增「本机只读接口（CLI / HTTP API / MCP）」章节（只绑回环、默认关闭、不常驻、不新增采集、递归脱敏、无写操作、同机边界）；归档清单补 `balance-history.json`，新增控制 socket 与 `api/` 状态目录（`api.pid` / `api.json` / `api.log`）的权限与清理说明。
- `README.md`：功能节重写「使用建议」为四类额度语义口径、新增「只读本机接口」条目；隐私节补只读接口段落；版本链、当前运行版本与更新日志表格加 v1.5.15 / 102 / 2026-11-14。`docs/使用说明.md` 与 `docs/API.md` / `docs/CLI.md` 的版本号和链接同步。
- `Resources/Info.plist`：`1.5.14 / 101` → `1.5.15 / 102`。

### 回归测试与现场验证改出来的真 bug

- `QuotaSemantics.accountClass` 判余额账户可用性的那行写成 `numericValue.flatMap { $0.isFinite && $0 > 0 } != nil`：`flatMap` 传回的是 `Bool?`，只要 `numericValue` 非空结果就永远 `!= nil`，于是 **-2 元、NaN 的读数也被当成可用余额账户**，一路渲染成「余额 ¥-2.00」。改成显式 `guard let amount …, amount.isFinite, amount >= 0`；负数 / NaN / 缺值归入不可用并给原因，**0 仍然是真实余额**（花完了），不降级成未配置。
- `QuotaForecastEngine.appendBalance` 在「同一时刻重复采样」分支里先就地覆盖、后面又无条件 `append`，**同一条样本被写成两条**，余额序列出现零跨度重复点，直接拉低 `dailyBurn` 的可信度。改成覆盖与追加二选一。
- 这两处分别由 `quota-semantics` 的「a negative balance reading is not a usable quota」和「a re-stamp of the same instant replaces the sample」抓出来；修完新增了两条锁定断言（NaN 不可用、0 元仍是余额账户）。
- **导出正文被 200 字符上限截断**（现场 `curl /export/usage.csv` 才发现，回归脚本装上本轮构建前一直按 SKIP 跳过）：`ReadOnlyPayloads.text()` 给展示文案设计的截断同样套在了 `content` 上，`/export/usage.json` 返回一段带「…」的不完整 JSON、`/export/usage.csv` 只剩两行，MCP 的 `export_usage` 一样。新增 `redactedText()`（只脱敏、不截断），HTTP 与 MCP 的导出通道都改走它；`test-api.sh` / `test-mcp.sh` 补上「与 CLI 逐字节一致」的比对，截断以后再也不可能悄悄过去。
- **CSV 的 UTF-8 BOM 被 JSON 解析器吃掉**：Foundation 的 `JSONSerialization` 把字符串值开头的 `U+FEFF` 当空白丢弃（Python 的解析器不会），所以即使不截断，HTTP / MCP 拿到的 CSV 也比 `energyctl usage csv` 少三个字节。改为由传输层按格式补回（`archiveText` / `archiveBody`：`csv` 补 BOM、`json` 不动，已有 BOM 不重复补）。
- `energyctl api status` 的 `appRunning`：桥没在监听时探测必然失败，旧代码把「探不到」写成 `false`，脚本会据此误判「算力环没运行」并去催用户开应用。现在探测不到时给 `null`（未知），只有桥在监听时才给 `true` / `false`；顺带把重复的两次 `/health` 探测合成一次。
- `/health` 的 `buildDate` 返回 Unix 秒，而 `/status`、`energyctl status` 与标题栏都是 `yyyy-MM-dd` 文本——同一个字段名两种格式。改为统一 `buildDateText`，回归里盯住格式。
- `energyctl mcp` 的 stderr 日志前缀重复（`mcp: mcp: stdin closed`）：`log()` 已经加了 `mcp: `，四条消息文本里又各带一遍。去掉消息内的前缀，`test-mcp.sh` 加断言「stderr 每行只有一层 `mcp: `」。

### 已知限制

- **窗口长度未知就不参与跨账户切换**：来源没给分钟数、标题也推不出长度时（例如某些账户的「当前时段」），该窗口只显示「窗口长度未知」，不给 pace 结论、不作为切换建议的两侧。这是「宁可不建议，也不给假的 100% 余量」的取舍。
- **余额可用天数需要历史样本**：`balance-history.json` 从本轮才开始写，覆盖安装后的头几次读取会显示「样本不足」，需要积累两天以上余额采样才出「日均消耗 / 约几天」。
- **只读桥不随应用启停**：`api start` 之后即使算力环退出，桥仍监听 19849 并持续返回 503；不需要时请 `energyctl api stop`。同机同用户的其它进程都能访问该回环端口，这是本机服务的固有边界，不提供鉴权。
- **`/status` 与 `get_status` 代理应用自己的 status 命令**：字段随应用版本演进，`schemaVersion` 只固定信封；脚本要稳定字段请优先读 `/advice` / `/quota` / `/forecast`。
- **MCP 无鉴权、无会话**：谁能启动这个二进制谁就能读；因此工具表严格只读，且所有响应过同一道脱敏。
- 本轮不做：系统额度告警通知、每日安全用量、7 天重置时间轴、项目 30 天账本、待命自恢复、模型榜交叉标记、专注 × 用量复盘（属后续批次）；UI 视觉、账户列表、预测算法本身未改；未 commit / push / 打 tag。

## 已本机安装（2026-11-08）· Mini 优惠行改为 DeepSeek 峰谷秒级倒计时（v1.5.14 · 第 101 版）

> 用户需求原文：「优惠那里改成deepseek，倒计时谷时 … 设计不用学习，ui我们自己设计，我要一个倒计时」。即把 Mini 条原来那条「最多两条强模型优惠」的静态文案，换成 **DeepSeek 当前时段（谷时 / 峰时）+ 距下次峰谷切换的秒级倒计时**；并明确不照搬参考图的卡片 / 徽章视觉，沿用项目自己的单色 Mini 条规范。本轮已 `build-app.sh`（release）+ `install-app.sh` 覆盖安装到 `~/Applications/算力环.app`，`Resources/Info.plist` 为 `1.5.14 / 101`、构建日期 `2026-11-08`；安装包二进制 SHA256 `41eebf13…a001`，`codesign --verify --deep --strict` 通过。回滚副本：`qa/install-backup-2026-11-08-v1.5.12/`（`1.5.12 / 99`）。
>
> 版本号说明：同一轮里先出的是 `1.5.13 / 100`（倒计时上线，竖条已验收）；随后在横条形态验收时发现 `.compact` 档把「谷时」两个字丢了、只剩灯点 + 时间，与用户「倒计时谷时」的要求不符，于是改完 `.compact` 排版再升为 `1.5.14 / 101` 重新安装。`1.5.13` 只在本机存活了几分钟，特此留痕以便对照。

- 数据口径（新增 `PricingPeriodCountdown.swift`，横条与竖条共用）：`quote(in:)` 只取 `snapshot.deepSeekQuote`，即 `PricingEngine.flashID` 那一条。**不取 `snapshot.nextTransition`**——后者是所有渠道 quote 里的全局最早变价，会被其他渠道的折扣开始时刻抢占，与 DeepSeek 峰谷切换不是同一件事。`periodTitle` 映射 `.offPeak → 谷时`、`.peak → 峰时`、`.flat → 常态价`、无数据 → `价格待更新`。
- 倒计时格式（`PricingFormatting.preciseCountdownText(until:now:)`）：固定 8 位 `HH:MM:SS`，小时跨天累计不封顶（周日晚到周一 09:00 会显示 `16:40:58` 这种量级），目标已过一律归零而不出负数，等 `EnergyStore.tick` 重算 snapshot 给出下一个切换点。没有下一次变价时用等宽占位 `--:--:--`，避免布局跳动。
- 刷新机制：两处都用 `TimelineView(.periodic(from: .now, by: 1))` 只局部重绘时间文案，**不发布每秒的 Store 状态**，与 `CompactCountdownButton`（雷达预告）、`CompactFocusButton`（专注秒数）同一模式。
- 横条（`CompactPricingButton`，重写）：`.full` 为「灯点 + DeepSeek + 谷时 + HH:MM:SS + chevron」；`.compact` 为「灯点 + 谷时 + HH:MM:SS」（省掉 DeepSeek 名称、**保留时段标签**，这是第 101 版修正的点）；`.icon` 只留灯点。时间始终 `monospacedDigit` + `layoutPriority(1)`，被压缩时先缩字号再考虑截断。
- 竖条（`SideRailView.swift` 的 `RailPricingRow`，重写）：贴边竖条里这一行独占 20 pt，同样是「灯点 + DeepSeek + 谷时 + HH:MM:SS」，与横条共用 `PricingPeriodCountdown`，避免两处文案和颜色漂移。
- 颜色与文字角色：谷时沿用价格灯的绿色语义（`EnergyVisualStyle.pricingGreen`），峰时与缺数据回归中性 `.secondary`；文字全部走 `EnergyTypography.Mini` 既有角色（`caption` 9.5 / `label` 9.5 / `signal` 11 bold rounded），没有引入新字号或新色相。`docs/UI设计规范.md` 已把「Mini 行的 DeepSeek 谷时标签与倒计时灯点」显式写进省钱灯的颜色例外范围。
- 其它接线：`PricingSnapshot.deepSeekQuote` 派生属性；`EnergyPanelController` 的「在 Mini 条显示省钱灯」菜单 tooltip 改为「DeepSeek 当前谷时/峰时与距下次变价的秒级倒计时」；`PricingSelfTest` 新增 7 条断言（秒级格式、跨天累计、到点归零、过期不为负、只认 DeepSeek Flash、目标为周一 09:00、周五晚判为谷时）。
- 验证：`check-ui-style.sh` PASS；整包 `swift build` debug 构建通过；`test-mini-layout.sh` / `test-dashboard-layout.sh` 快照无 FAIL；`--self-test` PASS。
- 现场验证（2026-11-08 17:58，周日，上海时间）：`energyctl status` 返回 `version 1.5.14`、`build 101`、`buildDate 2026-11-08`、`form rail`、`frame 168×179`。真实屏幕截取（`screencapture -R`，非 snapshot）确认竖条优惠行渲染为 `● DeepSeek 谷时 15:01:38`，绿色时段标签与 8 位数字完整无截断；间隔 14 秒二次截图为 `15:01:24`，恰好递减 14 秒，且 `17:58:36 + 15:01:24 = 周一 09:00:00`，与 DeepSeek 工作日 09:00 转峰时的规则一致。
- 已知限制：`energyctl snapshot` 仍然不能用来验收详情页与形态切换后的内容——切回 compact 后立刻 snapshot，渲染出来的还是上一页（价格详情）的残留 contentView，只是被裁进 168×179 的画布。这类验收改用真实屏幕截取。
- 边界与未做：倒计时完全由本机时钟驱动，不联网、不依赖价格表刷新；只覆盖 DeepSeek 一条，其它渠道的免费时段与折扣仍在详情页，Mini 行不再挤占推荐位；`status` 的 JSON 里没有单独的 pricing 字段，验证时段需要读窗口或详情页。

## 已本机安装（2026-11-08）· GitHub 同类项目竞品数据能力接入（v1.5.12 · 第 99 版）

> 本轮已运行 `scripts/build-app.sh`（release）+ `scripts/install-app.sh` 覆盖安装到 `~/Applications/算力环.app` 并启动。`Resources/Info.plist` 升到 `1.5.12 / 99`、构建日期 `2026-11-08`（沿用项目惯例：每次本地构建递增构建号，避免「版本号相同、内容不同」无法分辨）。旧包已 copy-only 备份到 `qa/install-backup-2026-11-08/算力环.app`（`1.5.11 / 98`，SHA256 `4c3a40bb…3466`）。安装包二进制 SHA256 `75424d9c4e87575a008e9196ab8eda71cb09fda0248002bbdf5a9f7505e634d0`，`codesign --verify --deep --strict` 通过，包内 `--self-test` PASS。完整调研报告见 `reports/竞品分析与优化清单-2026-11-08.md`。

- 调研与下载：用 GitHub REST API 定量检索 14 个同赛道仓库，完整下载 7 个「数据维度比我们强」的项目到被 gitignore 的 `qa/reference-repos/`（344 MB）：CodexBar（23,052★）、ccusage（19,355★）、codeburn（11,723★）、Claude-Code-Usage-Monitor（8,796★）、token-monitor（3,586★）、ClaudeBar（1,573★）、quotabar（54★）。「看数据最好哪些」分两口径：热度 CodexBar > ccusage > codeburn > Claude-Code-Usage-Monitor > token-monitor；数据能力 token-monitor > codeburn > CodexBar > ccusage > quotabar。核心差距：我们只有当日累计（跨天清零），无历史 / 成本接线 / 耗尽预测 / 阈值告警 / 导出。
- 第一阶段（纯 Foundation 内核，全部新增文件）：`UsageHistory.swift`（每日归档、成本函数、JSON/CSV 导出）、`QuotaForecast.swift`（最小二乘耗尽 ETA、pace、阈值告警、headroom）、`UsageInsightsSelfTest.swift`（60+ 断言）、`Tests/UsageInsightsTests.swift`、`scripts/test-usage-insights.sh`；`SelfTest.swift` 加挂接。
- 第二阶段（用户「继续」后真正接入运行中的应用）：
  - `UsageInsightsController.swift` + `UsageInsightsModels.swift`：把瞬时 `BalanceReading` 与项目 Token 转成时序样本、预测、告警、调度建议与本机归档；`QuotaHistoryStore` 落盘，重启后预测序列可继续。
  - `EnergyStore.swift`：新增 `insights` 发布状态，`applyBalance` / `applyProjects` / `tick` 后采样，`compactAdvice` / `balanceAdvice` 改走动态建议，新增 `exportInsights(_:)`；自检与快照模式不写用户目录。
  - `UsageAdvisor.swift`：保留旧 `advise(readings:now:)` 作 fallback，新增 `advise(readings:now:insights:)`；把原来写死的「doubao +12 / codex +8 / 其他 +4」偏好分抵消，改为预测驱动的动态加减分（重置前耗尽 −25、可用到重置 +8、余量备选 +35、受限账户 −10）。
  - 新增一级页签「趋势」：`EnergyPanelMode` / `DashboardTab` / `EnergyRefreshRequest` / `EnergyDashboardView` 补齐分支，新增 `TrendsDetailPanel.swift`（30 日柱图、预测、headroom、告警、导出按钮、成本未启用说明）。趋势页读本机归档，**不触发任何网络刷新**。
  - CLI：`EnergyCLI.swift` 支持 `show trends` 与 `export json|csv`；`EnergyPanelController.swift` 执行导出并在 `status` 增加 `insights`（`generatedAt` / `dayCount` / `todayTokens` / `forecastCount` / `beforeResetCount` / `headroom` / `recentAlerts`），结果增加 `exportPath` / `exportFormat`。
  - 回归：`InsightsControllerSelfTest.swift`（读数→时序→预测→归档落盘→重启恢复→失败读数→动态建议）；`ControlSelfTest.swift` 增加 CLI 路由与页签断言；`Tests/DashboardSnapshots.swift` 加入 `.trends`；`scripts/test-balance.sh` 补齐 `UsageHistory.swift` / `QuotaForecast.swift` / `UsageInsightsModels.swift` 三个编译输入；`.github/workflows/ci.yml` 登记 `test-usage-insights.sh`。
- 设计取舍（有上游源码依据）：上海本地日键、同 key 覆盖而非累加、失败 / stale 读数不进预测 / 调度 / 告警、不可用返回 `unknown(reason)` 而非 0、未定价返回 `nil` 而非 ¥0.00、成本价格由调用方注入避免编造单价、导出类型签名不含 devices / 凭据 / 路径。
- 验证：仓库 **15 个回归 / 样式脚本全部跑通**（`test-usage-insights` / `test-balance` / `test-rpc` / `test-reliability`（47 项）/ `test-project-usage` / `check-ui-style` / `test-mini-layout` / `test-dashboard-layout`（含 8 张趋势页快照）/ `test-account-ranking` / `test-focus-timer` / `test-grok-bot` / `test-grok-reset` / `test-mini-interaction` / `test-model-leaderboard` / `test-display-sleep-command`）。唯一例外是 `test-mini-interaction` 的 5 条「真实空格键」在无头夹具中拿不到键盘焦点，标为 `UNVERIFIED`（该脚本 24 PASS / 0 FAIL / 5 UNVERIFIED，退出码 0），属环境限制而非回归失败。整包 `swift build -c debug`（SDK 26.5、独立 scratch / module cache、`--disable-sandbox`）Build complete（19.93 s）；`CodexPetEnergy --self-test` PASS。
- 现场验证（2026-11-08 14:44，上海时间）：启动后 `energyctl status` 返回 `version 1.5.12` / `build 99` / `buildDate 2026-11-08`，`mode compact` / `form rail` / `visible true`；`show trends` 切换到趋势页成功，`export json` 返回 `exportPath ~/Library/Application Support/CodexPetEnergy/usage-export.json`。真实运行数分钟后 `insights` 已产出 `dayCount 1`、`todayTokens 161,200,599`、`forecastCount 3` 与一条 headroom（Grok Bot 剩 2% → DeepSeek 剩 100%），证明采样、归档、预测与调度链路在正式包里实际生效。本机目录已生成 `usage-history.json`、`quota-history.json`、`usage-export.json`。`snapshot` 仍只输出 compact 竖条视图（CLI 层已知限制，不影响窗口实际显示）。
- 边界与未做：成本估算未启用（见趋势页说明）；阈值告警目前只在趋势页与 `status.insights` 呈现，未接 `UNUserNotificationCenter` 系统通知；未做 provider 声明式插件化、WidgetKit、多设备同步、本地 HTTP / MCP、Sparkle；预测 ETA 与跨天归档尚未在真实账户上累计观察一整天。
- 并行会话核对：改动前确认 `SideRailView.swift` 等并行会话文件时间戳仍为 11-04，本轮未覆盖其改动；工作区仍有 30 余个未提交改动。

## 未发布（2026-11-06）· 贴边竖条形态补齐打包安装（v1.5.11 · 第 98 版）

- 反馈与根因：用户反馈「打开的是旧版」。核对发现 11-04 21:43 已用当时源码编译出带贴边竖条（rail）的可执行文件（`.build/.../release/CodexPetEnergy`，含 `rail` 字面量），但打包/安装那一步没有执行；`~/Applications/算力环.app` 一直是 16:41 的 `1.5.10 / 97` 包，二进制里检索不到 `rail`。两份包版本号相同、内容不同，所以界面看的是旧内容、版本号也看不出差别。
- 本轮：源码未改动，只补版本标识与打包安装。`Resources/Info.plist` 升到 `1.5.11 / 98`；用 `scripts/build-app.sh`（SDK `MacOSX26.5`、`CODEX_PET_ENERGY_DISABLE_SANDBOX=1`）重新打包，安装包 `~/Applications/算力环.app` 的二进制 SHA256 为 `4c3a40bb31439187309b66cdce851b0ce12f2e493e8d697f251832d214359466`（与构建产物一致），`codesign --verify --deep --strict` 通过。
- 安装验证：正常退出旧实例、覆盖安装后启动，`--cli status` 返回 `version 1.5.11`、`build 98`、`buildDate 2026-11-06`、`form rail`、`frame 168×179`；`snapshot` 渲染出竖条界面（豆包/失败、Grok Bot 8%、WorkBuddy、Codex 66%、DeepSeek ¥38.0 + 优惠行 + 专注行）。各账户读数刷新正常。
- 旧副本清理（用户要求「旧版都删除」，已完成）：删除 `~/Applications` 下 7 个 `算力环安装备份-*`、1 个 `算力环恢复暂存-*`、`~/Library/Application Support/算力环备份`（v1.5.9/96）；随后按同一要求删除唯一的回退归档 `~/Library/Application Support/算力环归档/算力环-v1.5.10-build97-2026-11-04.app`、`~/Library/Caches/CodexPetEnergy-mini2rows` 与 `CodexPetEnergy-rail`（各含 1.5.10/97 旧构建）、`~/.dsh/bot/workspace/算力环交付备份/…/installed-v1.5.10-97/算力环.app`，以及仓库内 gitignore 的本地旧产物：`.build-local/App-v75/算力环.app`、`.build-local/App/{Codex算力条,算力环}.app`、`.build-local/backups/pre-window-first-算力环.app`、`design/*/before/Codex算力条.app`（6 个，1.3.0）、`dist/release-v1.4.0/{算力环.app, CodexEnergyBar-v1.4.0-macOS-arm64.zip}`、`dist/upgrade-20261023/算力环.app` 与 `安装前备份-m2ey0euf/算力环.app`（1.4.0）。对已删除路径执行 `lsregister -u`，并重新注册 `~/Applications/算力环.app`；清理后全盘复查只剩 `~/Applications/算力环.app` 与构建输出 `~/Library/Caches/CodexPetEnergy/算力环.app`（两者均为 1.5.11/98），Spotlight 同 bundle id 结果只剩前者。1.4.0 的 `RELEASE_NOTES.md` 与交付补丁文件保留（属记录，不是可运行旧版）。
- 贴边竖条口径（沿用 `docs/CLI.md`）：宽 168 pt，每账户一行 26 pt，高度 = 9 + 26 × 行数 + 20 优惠行 + 20 状态行；低于 30%、读取失败或未配置的账户标红置顶，组内按百分比升序；拖动距屏幕边缘 24 pt 内吸附贴边，位置键为 `energy-rail-edge` / `energy-rail-top-y` / `energy-rail-x`；`form bar|rail` 切换，形态仍属于 `compact`。
- 未验证：多屏热插拔后竖条边缘位置、12 个账户全量行数、长时间挂机稳定性；本轮未重跑 `swift build` 全量回归以外的布局快照脚本。
- 版本 1.5.11 / 98。

## 未发布（2026-11-04）· Mini 取消 6 格上限 + 客户端开着即显示（v1.5.10 · 第 97 版）

- Mini 取消 6 格上限：可见账户上限由 6 提到 12（最多 4 行 × 3 列），高度仍为 50 × 行数 + 4 + 92 + 9，行数由可见账户数决定；7–9 个账户为 3 行 255 pt，10–12 个为 4 行 305 pt。账户多时不再因为排在 6 格之后被藏起来。
- 显示规则改为「客户端开着就显示」：豆包、WorkBuddy、WorkBuddy AI、百度搭子、千问办公、Qoder CN、Trae CN 与 Gemini 只在客户端没有运行时收起；客户端在运行时即使读取失败或未配置也照常显示。DeepSeek 未配置时仍隐藏，Codex 永不隐藏。未新增 Grok Bot / ZCode 的客户端映射。
- Gemini 纳入客户端跟随显示：凭据在本机磁盘/钥匙串，读取本身不依赖 Gemini 应用运行；Mini 条跟随应用开合只是“没开就不占格”的显示偏好，不是技术依赖。
- 回归与文档：可见性断言改为“客户端运行 + 读取失败/未配置 → 不隐藏，客户端未运行 → 隐藏”；Mini 布局契约改为 ≤4 行 / 12 格，并补充 7 个与 9 个账户 → 3 行 255 pt 用例；README、使用说明、隐私与数据、UI 设计规范与 CLI 文档同步新口径。未运行构建与快照。
- 版本 1.5.10 / 97。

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
| v1.5.19 | 108 | 2026-11-21 | 本机 release 安装，未发布 | 修「右键没反应」：`hitTest` 把右键 / Control+左键先落到容器视图再弹 `menuProvider()`（SwiftUI 子视图原本会吞掉这类事件）；Control+左键不再限定紧凑态与标题栏；状态项订阅 `[.leftMouseUp, .rightMouseDown]`，右键与 Control+左键弹同一份 `makeMenu()`，纯左键行为未动。菜单项内容 / 顺序 / 文案、拖动、点按跳转、Esc 全部不变；新增 `PanelMenuRouting` 路由表与 `PanelMenuRoutingSelfTest` |
| v1.5.18 | 106 | 2026-11-16 | 本机 release 安装，未发布 | 贴边竖条数值从 K·M 缩写改为完整数字（带千分位逗号，与总览卡 / help 同一口径）：视频行新增 `railVideoValueWidth = 92`（实测七位带逗号 88 pt + 4 pt 余量），账户行 `railValueWidth` 56 → 72（实测「1,729.7」66 pt + 4、「WorkBuddy AI」66 pt 名字预算 70 pt 的交集），积分 `1.7K → 1,729.7`；横条 `formattedValue(isDense: true)` 仍给 `1.7K`、168×273 尺寸与三态规则不变；`compactPoints` 删除 |
| v1.5.17 | 104 | 2026-11-15 | 本机 release 安装，未发布 | 贴边竖条新增固定「视频算力」区：LibTV / 小云雀积分按 K·M 压缩显示，点击打开总览；布局改为 9 + 26×账户 + 16 + 26×视频 + 20 + 20，只读同一份快照、不新增请求 |
| v1.5.16 | 103 | 2026-11-15 | 本机 release 安装，未发布 | 视频算力第二平台换成小云雀官方只读接口（Cookie 只读副本 + 现算签名，不扣积分）；到期 / 预计更新改为秒级倒计时并由卡片自己的 `TimelineView` 驱动；只读通道 schema 2，`localBalance` / `running` 退出；修掉 draft 价被标准档覆盖的取数错误 |
| v1.5.15 | 102 | 2026-11-14 | 本机 release 安装，未发布 | 额度语义分百分比窗口 / 现金余额 / 积分 / 不可用四类，跨账户建议只在百分比窗口之间给出；新增 `energyctl advise|quota|forecast|days|usage`、只读 HTTP API 与 MCP |
| v1.5.14 | 101 | 2026-11-08 | 本机 release 安装，未发布 | 横条窄形态补回「谷时 / 峰时」标签 |
| v1.5.13 | 100 | 2026-11-08 | 本机 release 安装，未发布 | Mini 省钱灯行改为 DeepSeek 谷时 / 峰时秒级倒计时 |
| v1.5.12 | 99 | 2026-11-08 | 本机 release 安装，未发布 | 竞品数据能力接入：趋势页、每日归档、耗尽预测、动态建议、JSON / CSV 导出 |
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
