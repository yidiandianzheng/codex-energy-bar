# 算力环

在 Mac 浮窗和菜单栏查看 AI 额度、重置预告、项目用量和系统状态。

[下载 v1.5.48 · 第 157 版（Apple Silicon）](https://github.com/yidiandianzheng/codex-energy-bar/releases/download/v1.5.48/SuanLiHuan-v1.5.48-157.zip) · [使用说明](docs/使用说明.md) · [更新日志](CHANGELOG.md)

![算力环紧凑界面，演示数据](docs/images/demo-mini.png)

## 休息动画

默认专注 45 分钟，休息 5 分钟。右键点「随机预览休息动画」可以先看小鱼和小乌的五套动作。

- 点右上角「关闭动画」收起本次画面，休息计时和已开启的音乐继续，下次休息照常提醒。
- 点「跳过休息」或按 Esc 会结束本次休息。预览时按 Esc 只退出预览。
- 想一直用小卡片，右键取消勾选「全屏休息动画」。音乐可以单独关闭或调节音量。

安装包包含 12 首 Mureka 生成的休息音乐。歌曲不随源码提供，也不适用源码的 MIT 许可。从源码构建时保留提示音，缺少完整曲库时自动隐藏歌单。

## 功能

- **账户**：顶部切换 Codex / DeepSeek / Gemini / 豆包 / WorkBuddy / WorkBuddy AI / 百度搭子 / 千问办公 / Qoder CN / Trae CN / ZCode / Grok Bot，查看选中账户的额度细节；Codex 显示各窗口重置时间与接口提供的重置券信息。ZCode 读客户端登录态与套餐额度（同一模型多份权益只留最紧的一份，未生效的活动额度不计入）。Grok Bot 读取自己的活动账户，显示剩余、最近同步、预计恢复与重置观测；统一套餐按周，旧套餐按账户返回周期。每 5 分钟刷新，到恢复时间额外复查。额外临时重置暂无可靠概率数据，不套用 Codex 雷达。
- **今日用量**：明确区分 Codex 今日本机 Token、Gemini 当前 5 小时窗口用量、豆包本时段用量、DeepSeek 今日观测消耗；WorkBuddy、WorkBuddy AI、百度搭子、千问办公、Qoder CN 与 Trae CN 身份或基线无法确认时明确显示今日观测未知，其详情保留接口提供的本周期用量。缺少可信基线时显示未知。下方按项目统计本机当天 Token。
- **情报 · 重置雷达 / 模型榜 / 资讯**：顶部「情报」页用胶囊切换三个子页，避免页签过密；三个子页各自保留刷新按钮与缓存，单源失败不影响其他页面。
- **重置雷达**：参考两个免费公开来源；有效时间预告标为“来源预告”，与预测概率分开显示。撤回、完成或过期后清除相关预告。
- **模型榜**：每 24 小时从 OpenRouter 更新一次，提供能力、性价比、价格、热度四榜；四榜只显示近半年上线的模型，新秀雷达看近 30 天；新模型与 AA 指数会自动并入，抓取失败保留上次快照。
- **资讯**：聚合 OpenAI、Hugging Face、Hacker News、TechCrunch AI、The Verge AI 与量子位的公开 RSS，按今天 / 昨天 / 更早分组；每 30 分钟自动更新，点击标题在浏览器打开原文，不需要登录或 API Key。
- **总览**：四列展示账户与状态、剩余、用量、恢复。Codex 以当前 5 小时窗口为主数字、周额度作副行；Gemini 以当前 5 小时窗口为主数字、每周限额作副行；豆包以当前时段为主并核对全部个人套餐限制；使用建议仍按各账户最紧的窗口判断。金额保留原币种；DeepSeek 优先读取人民币（CNY），千问办公、Qoder CN 与 Trae CN 显示积分余额（保留 1 位小数；有套餐总额时附剩余百分比）。点行进入对应账户，DeepSeek 直接展示金额。
- **使用建议**：Mini 条与总览页根据剩余额度、余额和重置时间推荐现在优先用哪个 AI（不接外部 API、不联网计算）。额度分四类分别处理，互不换算：**百分比窗口**（Codex、Gemini、豆包的个人套餐窗口）可跨账户比较；**现金余额**（DeepSeek）只按自己的消耗序列估「日均消耗 / 约几天」，估不出来就明说「无法估算」，绝不当成 100% 余量；**积分池**（WorkBuddy、千问办公、Qoder CN、Trae CN 等）只展示、不参与排名与切换；**不可用**（读取失败 / 未配置 / 已过期）只给原因，不渲染成「已用 0%」，也不产生预测、告警与调度。「建议改用 X」只在两个百分比窗口账户之间、且长窗口（≥24 小时）确实存在余量优势时才出现；5 小时这类短窗口耗尽只会提示「等这个窗口重置」，不会把你推去另一个同样快耗尽的账户。文案里的余量数字取自真正触发建议的那个窗口。
- **视频算力**（总览页顶部卡片 + 贴边竖条固定区）：只读展示三个平台。LibTV（LiveTV）给会员套餐、可用积分与到期倒计时，并按 LibTV 官方试算接口的实时倍率折算 Seedance 2.5 480P、Wan 3.0 480P / 720P / 1080P 还能生成多少分钟；小云雀给 vip / gift / purchase 拆分后的可用积分、官方每秒价目折算的同一组四档分钟数，以及下次积分更新日期；新片场 AIGC 给本机 Shotlab CLI 读到的创作币余额与空间名。到期与更新倒计时每秒走字，时间戳精确到秒；小云雀的更新日期由近两笔「订阅积分」发放记录 +1 自然月推断，卡片写「预计更新」并注明推断口径，不会伪装成官方承诺。三个平台与编程账户余额、切换建议、账户排序完全分开，也不进入积分池排名；贴边竖条里那一区只是同一份快照的另一种排布，积分写完整的千分位数字（`33,974`、`10,093.4`），不做 K / M 缩写，横条（bar）形态仍不显示视频。完整报价可进入预算试算，按平台和规格筛选，比较积分及人民币。卡片随顶部刷新，试算不扣积分、不提交任何生成任务；未登录、网络失败或凭据失效只给可读提示，绝不补 0。
- **只读本机接口**：`energyctl advise|quota|forecast|video|days|usage` 输出机器可读 JSON；`energyctl api start` 起一个只监听 `127.0.0.1:19849` 的只读 HTTP 桥（默认关闭、不注册后台服务、只接受 GET/HEAD），`energyctl mcp` 在标准输入输出上提供七个只读 MCP 工具，供 Codex / Qoder 一类客户端直接读额度结论。三条通道与面板同源，响应不含凭据、项目路径与会话正文。详见 [API 文档](docs/API.md)。
- **使用趋势**（一级页签）：把每日 Token 归档成 30 日柱图，并按最近一小时的消耗速度给出额度耗尽预测、节奏第二意见、跨账户调度建议和 80 / 95 / 100 阈值告警；页面可直接导出 JSON / CSV，终端可用 `energyctl export json\|csv`。数据全部存在本机，归档保留 730 天、按上海自然日切分；失败或过期读数只展示、不参与预测。成本估算暂未启用（日志无模型归属、价格口径不一致），未定价数据留空而不显示 ¥0.00。已随 v1.5.12 / 第 99 版打包安装到 `~/Applications/算力环.app` 并现场验证。
- **系统**（一级页签）：只读显示本机运行状况——CPU 使用率与 1 分钟负载、内存已用 / 总量、磁盘已用 / 总量、上下行速率、macOS 热压等级、可读进程合计能耗（瓦），以及按最外层 `.app` 归并的「占用最高的应用」Top 5（可切 CPU / 内存 / 能耗三个排序）。只在页面可见时每 2 秒采样一次，切走页签、隐藏浮窗或退出应用立刻停表；数据全部来自本机公开接口，不联网、不调 shell、不落盘、不需要 root，也不显示任何进程路径、PID、UID、用户名或硬件序列号。热状态是 macOS 给的热压等级（正常 / 偏热 / 较热 / 过热），不是摄氏度；读不到的读数一律显示「—」，不补 0。入口：展开页「系统」页签、「更多 → 打开系统监测」或 `energyctl show system`。
- **省钱灯**（一级页签）：Mini 条常驻一行显示 **DeepSeek 当前时段（谷时 / 峰时）与距下次峰谷切换的秒级倒计时**（`HH:MM:SS`，每秒刷新），横条与贴边竖条同一口径；倒计时只取 DeepSeek Flash 的下一次变价，不混用其他渠道的折扣开始时刻。Mini 条保持单色：谷时 / 峰时只用文字区分，红绿黄价格灯留在「省钱灯」页。点开可看到每个模型/渠道的当前折算价、输入/输出/缓存命中价、打几折、下次变价、价格日历，以及复用模型榜的「全平台价格（OpenRouter 美元价）」对照；免费额度与强模型优惠仍列在详情页，Mini 行不再挤占推荐位。不联网抓国内价格，价格核对日期与免费额度复核日期分别显示。分时与活动折扣规则见[价格与折扣](docs/价格与折扣.md)。
- **Mini 条按需显示**：紧凑条顶行只显示正在使用的账户实时数字，豆包、WorkBuddy、百度搭子、千问办公、Qoder CN、Trae CN 客户端未运行时自动隐藏、打开后自动出现，读取失败或账户未配置也照常显示；Gemini 登录态的读取本身不依赖客户端运行，但 Mini 条显示跟随客户端开合：Gemini 应用没开时收起，打开后出现（读取失败或未登录也照常显示）；ZCode 与 Grok Bot 只读本机登录态，客户端没开也能显示上次读数。「更多」里可关闭自动隐藏。点哪一项进对应页面。
- **专注倒计时** 默认工作 45 分钟、休息 5 分钟。支持暂停、推迟和跳过，提醒方式见[休息动画](#休息动画)。
- **AI 24小时待命**：Mini 条保留一个开关，在「更多 → 待命方式」选择熄屏待命或可视待命。熄屏模式只阻止电脑空闲睡眠，并在后台异步请求系统显示器休眠；不将亮度调零，也不盖黑幕。请求失败或超时会提示并回退；关闭会取消进行中的请求，正常退出会等待子命令清理而不阻塞界面。唤醒后是否需要解锁由 macOS 设置决定，锁屏可能中断依赖桌面操作的 AI；后台命令行任务仍需单独验证。可视模式保持屏幕亮着。使用电池且电量不高于 15% 时自动关闭；MacBook 合盖仍可能休眠。旧版亮度恢复入口只在仍有待恢复记录时显示。
- **桌面浮窗**：拖动定位，点击展开详情，六档界面大小，跟随系统深浅外观；菜单栏图标可显示或隐藏。Mini 条背景半透明，不遮挡桌面内容；展开页用实底保证数字可读。
- **版本信息**：展开页标题栏第三行显示版本号、第几版和构建日期；「更多 → 关于 算力环」与 `energyctl status` 同样可查，完整记录见[更新日志](CHANGELOG.md)。

## 下载与安装

适用于 **macOS 13 及以上的 Apple Silicon Mac**。Intel 兼容性尚未验证。查看账户额度前，请先在本机 Codex 登录；支持的 Codex 安装位置见[使用说明](docs/使用说明.md#额度读取失败)。

1. 下载上方 ZIP，双击解压。
2. 在 Finder 按 **Shift + Command + G**，输入 `~/Applications` 进入用户“应用程序”文件夹；若不存在，先在个人文件夹中新建 `Applications`。
3. 将 `算力环.app` 拖入该文件夹，双击打开。
4. 若 macOS 因未公证阻止打开，先尝试启动一次，再到“系统设置 → 隐私与安全性”对该应用选择“仍要打开”。

应用也可从系统 `/Applications` 目录运行；仓库中的安装与 CLI 脚本默认使用 `~/Applications/算力环.app`。

> **从旧版本升级**：应用已由「Ai算力监控」更名为「算力环」，安装路径变为 `~/Applications/算力环.app`。旧版应用不会自动删除，请手动删除 `~/Applications/Ai算力监控.app`；开启过登录自启动的，需重新执行 `scripts/enable-login-item.sh` 更新启动项。浮窗位置、尺寸与本机配置目录 `~/.config/codex-energy-bar` 沿用不变。

下载包使用**本地签名，未经过 Apple 公证**。应用没有 Dock 图标；打开后查看桌面浮窗或菜单栏图标。默认不开机自启，不安装额外后台服务。

## 基本操作

- 点击浮窗的额度、Token 或雷达区域，进入对应页面（账户 / 今日用量 / 情报）；按 **Esc** 收起。
- 拖动浮窗移动位置；“更多”中可调整尺寸、恢复默认位置、隐藏或退出。
- 点击菜单栏算力图标显示或隐藏浮窗；刷新按钮只刷新当前页面。

更多操作、异常排查及倒计时规则见[使用说明](docs/使用说明.md)。本地自动化命令见 [CLI 文档](docs/CLI.md)；给脚本与 AI 客户端的只读 HTTP API / MCP 见 [API 文档](docs/API.md)。

## 数据来源与计算

账户额度来自本机 Codex 的 `account/rateLimits/read`。读取失败保留上次成功值并标记；Codex 超过 3 分钟、其他余额超过 15 分钟未成功更新时退出当前推荐，应用时钟会自动更新状态。所有限制窗口均有可用额度时才推荐，全部不可用时不指定账户。

总览页读取以下额外账户（分别独立、失败互不影响）：

- **DeepSeek**：官方 `https://api.deepseek.com/user/balance`，使用本机已有的 API Key（可在 `~/.config/codex-energy-bar/sources.json` 指定）。
- **OpenAI API**：可选。`~/.config/codex-energy-bar/sources.json` 的 `openai.apiKey`（个人账号 Key `sk-`，环境变量 `OPENAI_API_KEY` 备选）读取网页控制台同款的未文档化余额接口 `https://api.openai.com/v1/dashboard/billing/credit_grants`，显示可用余额（US$）、总额 / 已用与最近到期日；项目 Key 无 billing 权限（403）。接口下线时退回手动登记的「API 订阅权益」卡，该卡始终保留。Key 只在本机，只发往 api.openai.com。
- **Gemini**：读取 Gemini 应用本机的加密登录态（钥匙串条目「Gemini Safe Storage」提供解密密钥，refresh token 只在内存中解密），向 Google 官方 `robinfrontend-pa.googleapis.com` 查询当前 5 小时窗口与每周限额；token 不落盘、不外传。
- **豆包**：经 macOS 钥匙串授权后，在本机内存中解密豆包客户端自己的登录 Cookie，读取会员额度窗口；Cookie 不落盘。
- **WorkBuddy**：通过 WorkBuddy 客户端自己的本机 IPC 只读查询订阅积分，应用不读取或保存其 token；WorkBuddy 客户端需要保持运行。
- **WorkBuddy AI**（国际版）：与国内版走同一套本机 IPC 协议，只是读取 `~/.workbuddy-ai` 下的通道配置；同样不读取或保存其 token，客户端需要保持运行。
- **百度搭子**：在本机内存中解密百度搭子客户端自己的登录 Cookie（AES-256-GCM），查询官方积分接口的套餐与赠送包余额、到期时间；Cookie 不落盘、不外传。
- **千问办公**：通过千问办公客户端自己的本机 MCP 通道（Unix socket）只读查询积分用量，应用不读取、解密或保存其登录 token；客户端需要保持运行。
- **Qoder CN**：读取 Qoder CN 客户端自己的加密登录文件，密钥由 macOS 钥匙串条目派生，token 只在本机内存中解密使用；随后向 Qoder 官方 `openapi.qoder.com.cn` 查询套餐与附加包积分用量。token 不落盘、不外传。
- **Trae CN**：读取 Trae CN 客户端全局状态中的加密登录信息（AES-128-CBC，密钥由文件内的随机密钥与内置掩码派生，不需要钥匙串），token 只在本机内存中解密使用；随后向 Trae 官方 `api.trae.cn` 查询权益包积分用量。token 不落盘、不外传。
- **LibTV（LiveTV）**：只读本机 LibTV 登录凭据中的 `usertoken`，向 LibTV 官方账户、积分明细与视频试算接口查询会员套餐、可用积分、到期时间与各视频模型的每秒积分倍率；只发试算请求，不生成视频、不提交任务、不充值，也不修改 LibTV 任何数据。token 不打印、不写入响应。
- **小云雀**：登录态复用本机小云雀客户端的 Cookie 库（`~/Library/Application Support/小云雀/Cookies`）。读取方式是把数据库（连同 `-wal` / `-shm`）复制到临时目录，以只读模式打开副本，只取 `host_key` 命中 `jianying.com` 的 `name` / `value` 两列拼成请求头，原库绝不写回，副本用完即删；请求会话 ephemeral，Cookie 只在内存里活一次刷新，不落盘、不共享。随后向小云雀官方 `xyq.jianying.com` 的三个查询接口取积分余额、每秒价目与积分流水，不调用生成、购买、领取、加速或付费下载接口，不扣积分。桌面余额不可用时，尝试由已登录的本机小云雀官方 CLI 执行 `pippit-tool-cli get-credit-balance --team-id 0`，只读个人空间有效积分，不改变默认空间，不合并桌面端会员明细和更新日期。两种方式均不可用时保留失败原因；官网订阅记录仅在本机用 CLI 状态核对账号摘要，不保存原始账号编号、昵称或凭据。
- **新片场 AIGC**：不读取网页 Cookie，也不接触登录令牌；通过本机官方 `shotlab` CLI 的 `credits balance --json` 查询余额（`~/.local/bin/shotlab`，找不到时依次尝试 Homebrew 路径），登录态与令牌刷新由 CLI 自己管理。本应用读取创作币余额与空间名，必要时用 `shotlab account list --json` 核对本机个人空间，不发起生成、上传或消费请求；找不到 CLI 时显示「未找到 Shotlab CLI」。

省钱灯使用应用内置的静态价格表（核对日期 2026-10-23），不请求价格页；DeepSeek 峰谷、周末与法定节假日规则、WorkBuddy 积分折扣和千问渠道活动都写在对应行内，价格变动后更新应用或本地数据。

项目 Token 来自 `~/.codex/sessions` 和 `~/.codex/archived_sessions`，按上海时区自然日统计。总量为**输入 + 输出**，缓存输入和推理输出已包含在各自主项中，不重复相加。账户额度百分比与本地 Token 不能直接换算；统计不包含其他电脑的日志。

重置雷达参考 [Codex Resets](https://codex-resets.com/zh-CN) 与 [codex-reset.com](https://codex-reset.com/zh/)，无需会员或 API Key：

- 只有一站数据有效时使用该站；两站数据有效且均为未来 24 小时窗口时，各占 50% 取算术平均。
- Codex Resets 公布带日期和时刻的常规重置预告时，浮窗显示“来源预告”和倒计时；来源数据过期、预告撤回、重置完成或超过预告时刻 2 小时后清除预告。
- 不同预测窗口分别展示，不跨窗口平均；缺失、无效或过期数据不当作 0%。两站数据都要求在 30 分钟内更新。
- 详情保留各站原值、时间和链接。第三方预告不代表 OpenAI 官方确认，也不会被自动换算成 100%；双源平均是本应用计算的参考值，未经概率校准。

## 隐私

会话日志与项目统计在本机读取和计算，本应用不上传会话内容、项目路径或 Token 统计，也不修改 Codex 会话日志。账户登录与账户请求由本机 Codex 处理。

余额请求只发往 DeepSeek、OpenAI（`api.openai.com`，仅配置了 `openai.apiKey` 时）、Gemini、豆包、百度搭子、Qoder CN、Trae CN、ZCode、Antigravity（`daily-cloudcode-pa.googleapis.com`）与 Cursor 官方服务（Grok Bot 自己的活动账户）的接口；视频算力另按需向 LibTV 官方账户、积分与试算接口发只读请求，只带本机 LibTV 登录 token；小云雀按需使用桌面会话查询官方接口，余额不可用时由本机官方 CLI 查询个人空间，应用不读取 CLI 登录令牌；新片场 AIGC 在本机只读查询余额及个人空间状态，不读取也不转发其登录令牌。三者都不提交生成任务、不扣积分，token 与 Cookie 都不写盘、不出现在任何输出里。WorkBuddy 与千问办公的查询由各自客户端在本机完成，应用不代发。省钱灯使用应用内置的静态价格表，不请求价格页面。雷达与资讯会请求各自的公开站点，向站点发送 IP 地址、应用请求标识等常规网络信息；资讯只读取公开 RSS，不登录、不使用 Cookie，摘要缓存在本机。点击来源链接会在浏览器打开网页。浮窗设置、资讯缓存和今日观测账本保存在本机；所有刷新随应用退出而停止。

「趋势」页不新增网络请求：每日归档、额度读数序列、余额消耗序列、耗尽预测和导出都只在本机 `~/Library/Application Support/CodexPetEnergy/` 读写（`usage-history.json`、`quota-history.json`、`balance-history.json`、`usage-export.json|csv`），只含聚合数值与采样时刻，不含凭据、会话正文或项目路径；删除这些文件即可清除本机历史。详见[隐私与数据说明](docs/隐私与数据.md#用量趋势的本机归档)。

只读接口同样不越本机一步：`energyctl` 走同用户 Unix socket；`energyctl api start` 起的 HTTP 桥**默认关闭**、只监听 `127.0.0.1:19849`、只接受 GET/HEAD、不注册 launchd 或任何后台常驻服务，`api stop` 即退出；`energyctl mcp` 只用标准输入输出通信，不占端口。三者都不重新请求厂商接口，只是把应用已在本机内存里的结论序列化出去（视频算力网络刷新由应用自身的只读监控完成），响应递归过脱敏，不含 token、Cookie、API key、项目路径与会话正文，也没有任何改状态的端点。详见 [API 文档](docs/API.md)。


重置闹钟可选用系统提醒事项和邮件。邮箱地址须自行配置，安装包不附个人设置。开启相关功能前请核对接收地址及系统授权。

## 从源码构建

需要 Git、Swift 6 工具链和 macOS SDK（可通过 Xcode 或 Command Line Tools 提供）。

```bash
git clone https://github.com/yidiandianzheng/codex-energy-bar.git
cd codex-energy-bar
./scripts/build-app.sh
```

脚本输出生成的 `.app` 路径。可用 `CODEX_PET_ENERGY_SDK` 指定 SDK，`CODEX_PET_ENERGY_BUILD_DIR` 指定应用输出目录，`CODEX_PET_ENERGY_SWIFT_BUILD_PATH` 指定独立构建缓存，`CODEX_PET_ENERGY_BUILD_DATE` 指定写入 App 包的构建日期（默认取打包当天，Asia/Shanghai）。内部可执行文件名仍为 `CodexPetEnergy`。

如果构建时报错 `external macro implementation type 'SwiftUIMacros.StateMacro' could not be found`，说明当前命令行工具链的默认 SDK 缺少 SwiftUI 宏插件（安装完整 Xcode 通常可解决）；也可以用 `CODEX_PET_ENERGY_SDK` 指向一个可用的 `MacOSX*.sdk`。

本机已用现有 `MacOSX26.5.sdk` 完成整包调试编译，绕过默认 SDK 的宏插件缺失。内存或系统盘紧张时，可用逐文件调试构建（默认仍为 release；调试包体积通常较大）：

```zsh
CODEX_PET_ENERGY_SDK=/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk \
CODEX_PET_ENERGY_BUILD_CONFIGURATION=debug \
zsh scripts/build-app.sh
```

可设置 `TMPDIR`、`CODEX_PET_ENERGY_SWIFT_BUILD_PATH` 和 `CODEX_PET_ENERGY_BUILD_DIR` 到空间充足的磁盘，分别放临时文件、编译缓存和 App。`CODEX_PET_ENERGY_MODULE_CACHE` 可复用同一 SDK 的模块缓存；模块缓存不能直接迁移后继续使用。

[贡献指南](CONTRIBUTING.md) · [安全问题](SECURITY.md) · [MIT 许可](LICENSE)
