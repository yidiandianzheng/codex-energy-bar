import Foundation

// 视频算力：与编程账户完全分开的只读模块。
// 本文件只用 Foundation，方便 scripts/test-video-compute.sh 用 swiftc 单独编译做 fixture 测试。
// 视频平台不进入 BalanceProvider.allCases、编程账户余量、换号建议或 Mini 紧凑栏布局。

enum VideoPlatformKind: String, Equatable {
    case libtv
    case xiaoyunque
}

/// 与 BalanceState 同构的只读状态机：loading / ok / unconfigured / failed / stale。
/// 视频平台没有可横向比较的「余量百分比」，任何缺失都只给原因，不填 0。
enum VideoComputeState: Equatable {
    case loading
    case ok
    case unconfigured(String)
    case failed(String)
    case stale(String)

    var name: String {
        switch self {
        case .loading: "loading"
        case .ok: "ok"
        case .unconfigured: "unconfigured"
        case .failed: "failed"
        case .stale: "stale"
        }
    }

    /// 失败 / 未配置 / 旧数据时可供卡片直接显示的文案。
    var message: String? {
        switch self {
        case .ok, .loading: nil
        case .unconfigured(let text), .failed(let text), .stale(let text): text
        }
    }

    var isUsable: Bool {
        if case .ok = self { return true }
        return false
    }
}

/// 积分余额。LibTV 给会员 / 赠送拆分与官方到期时间；小云雀给 vip / gift / purchase 拆分
/// 与「按近两月发放推断」的下次更新时间。缺字段一律 nil，绝不伪造 0。
struct VideoBalance: Equatable {
    var points: Double?
    var memberPoints: Double?
    var bonusPoints: Double?
    var expiresAt: Date?
    var nextResetAt: Date?
    /// 下一次积分更新日期：LibTV 直接取官方 `nextResetAt`（不是估算）；
    /// 小云雀由最近两笔订阅发放记录推算，`updateIsEstimated` 为 true。
    var nextUpdateAt: Date? = nil
    /// true 表示 `nextUpdateAt` 是推断值，UI 必须写「预计更新」并标注推断来源。
    var updateIsEstimated: Bool = false
}

struct VideoPlatformReading: Identifiable, Equatable {
    static let libtvID = "libtv"
    static let xiaoyunqueID = "xiaoyunque"
    static let libtvTitle = "LibTV（LiveTV）"
    static let xiaoyunqueTitle = "小云雀"

    let id: String
    let title: String
    let kind: VideoPlatformKind
    var state: VideoComputeState
    var plan: String? = nil
    var balance: VideoBalance? = nil
    /// 平台级附加说明（成功时使用，例如「按官方试算价折算」）。
    var message: String? = nil
    var quotes: [VideoModelQuote] = []
    var note: String? = nil

    func withState(_ state: VideoComputeState) -> Self {
        var copy = self
        copy.state = state
        return copy
    }

    var pointsText: String { VideoComputeText.points(balance?.points) }
    var expiresText: String { VideoComputeText.expires(balance?.expiresAt) }
    var updateText: String { VideoComputeText.update(balance?.nextUpdateAt) }

    // MARK: 侧边条（rail）用的短标签与三态文案

    /// rail 一行只有约 112 pt 名字宽，全称「LibTV（LiveTV）」会被截断，这里给短标题。
    var railTitle: String {
        switch kind {
        case .libtv: "LibTV"
        case .xiaoyunque: "小云雀"
        }
    }

    /// rail 数值列：ok / stale 用完整积分（与 help、总览卡同一口径，不做 K / M 缩写），
    /// 其余状态给固定短词。任何状态都不填 0；读不到数值就是「—」。
    var railValueText: String {
        switch state {
        case .loading: "…"
        case .failed: "失败"
        case .unconfigured: "未配"
        case .ok, .stale: VideoComputeText.points(balance?.points)
        }
    }

    /// 说明文案的明细段，help 与无障碍共用一份，避免两处口径漂移。
    /// 缺字段就少一段：没有到期时间就不写，不猜。
    var railDetailParts: [String] {
        switch state {
        case .loading: return ["正在读取"]
        case .unconfigured(let message): return ["未配置（\(VideoComputeText.sanitize(message))）"]
        case .failed(let message): return ["读取失败（\(VideoComputeText.sanitize(message))）"]
        case .ok, .stale:
            var parts = ["当前积分 \(VideoComputeText.points(balance?.points))"]
            if let expiresAt = balance?.expiresAt {
                parts.append("到期 \(VideoComputeText.dateTime(expiresAt))")
            }
            if let nextUpdateAt = balance?.nextUpdateAt {
                parts.append(balance?.updateIsEstimated == true
                             ? "预计更新 \(VideoComputeText.dateTime(nextUpdateAt))（按近两月发放推断）"
                             : "下次更新 \(VideoComputeText.dateTime(nextUpdateAt))")
            }
            if case .stale = state { parts.append("旧数据") }
            return parts
        }
    }

    var railHelpText: String {
        (["视频算力 · \(railTitle)"] + railDetailParts).joined(separator: "，") + "。单击查看总览"
    }

    var railAccessibilityValue: String { railDetailParts.joined(separator: "，") }

    /// ok 或 stale 都可能带上次成功读数；loading / unconfigured / failed 不展示数值。
    var showsData: Bool {
        if state.isUsable { return true }
        if case .stale = state { return true }
        return false
    }

    static var loading: [VideoPlatformReading] {
        [VideoPlatformReading(id: libtvID, title: libtvTitle, kind: .libtv, state: .loading),
         VideoPlatformReading(id: xiaoyunqueID, title: xiaoyunqueTitle, kind: .xiaoyunque, state: .loading)]
    }
}

struct VideoComputeSnapshot: Equatable {
    var generatedAt: Date? = nil
    var lastAttemptAt: Date? = nil
    var platforms: [VideoPlatformReading] = []

    static let loading = VideoComputeSnapshot(platforms: VideoPlatformReading.loading)

    func platform(_ id: String) -> VideoPlatformReading? {
        platforms.first { $0.id == id }
    }

    var libtv: VideoPlatformReading? { platform(VideoPlatformReading.libtvID) }
    var xiaoyunque: VideoPlatformReading? { platform(VideoPlatformReading.xiaoyunqueID) }

    /// rail 的视频平台行：快照里还没有平台时退回 loading 占位，
    /// 让窗口高度与内容在首帧就一致，不会出现「有窗口没内容」的空行。
    var railReadings: [VideoPlatformReading] { platforms.isEmpty ? VideoPlatformReading.loading : platforms }
}

/// 一个「模型 + 分辨率」的报价项。LibTV 走 5 秒免费试算，小云雀直接读每秒价目，
/// 所以样本时长与接口标识按平台分别给出；`benefitType` / `resourceID` 只在小云雀使用。
struct VideoModelQuote: Identifiable, Equatable {
    let id: String
    let modelID: String
    let title: String
    let resolution: String
    var pointsPerSecond: Double? = nil
    var sampleDurationSeconds: Int = 5
    var sampleCost: Double? = nil
    var minutesRemaining: Double? = nil
    /// 单个试算失败时保留该项，只把原因挂在行内，不拖垮整个平台。
    var failureReason: String? = nil

    var hasRate: Bool { pointsPerSecond != nil }
    var rateText: String { VideoComputeText.rate(pointsPerSecond) }
    var minutesText: String { VideoComputeText.minutes(minutesRemaining) }
    /// 失败原因由各平台构造器写死（LibTV「试算失败」、小云雀「价目读取失败」），这里只兜底。
    var failureText: String? { hasRate ? nil : (failureReason ?? "读取失败") }
}

/// 固定报价组合。费率永远来自接口返回，不在生产代码里写死。
struct VideoQuoteDefinition: Equatable, Identifiable {
    let id: String
    let modelID: String
    let title: String
    let resolution: String
    /// 小云雀价目按 `benefit_type` 分组（例如 seedance 的 draft 档）。
    var benefitType: String? = nil
    /// 小云雀价目所在的资源 id；与 `benefitType` 组合定位一条报价。
    var resourceID: String? = nil
    /// 官方点名给这一行自己的资源 id（例如 draft 档带 `_draft_` 后缀）。
    /// 这些 id 可以按裸 id 取价；查询用的 `resourceID` 不行——同一资源常装着别的档位价。
    var ownResourceIDs: [String] = []

    /// 在小云雀返回的价目表里查找本项。候选键由 `XiaoyunqueParsing.priceKeys` 给出，
    /// 顺序即精确度；匹配不到就是 nil，由行内显示「价目读取失败」，绝不拿别的权益的价凑数。
    func rate(from prices: [String: Double]) -> Double? {
        for key in XiaoyunqueParsing.priceKeys(for: self) {
            if let value = prices[key] { return value }
        }
        return nil
    }
}

enum VideoQuoteCatalog {
    /// LibTV 官方试算的样本时长（秒）。
    static let sampleDurationSeconds = 5
    /// 小云雀价目本身就是「积分 / 秒」，样本时长按 1 秒表达。
    static let xiaoyunqueSampleDurationSeconds = 1

    static let libtvSeedance480p = VideoQuoteDefinition(id: "libtv-seedance-2.5-480p",
                                                        modelID: "star-video2.5-draft",
                                                        title: "Seedance 2.5 480P",
                                                        resolution: "480p")
    static let libtvWan480p = VideoQuoteDefinition(id: "libtv-wan-3.0-480p",
                                                   modelID: "wanx3.0",
                                                   title: "Wan 3.0 480P",
                                                   resolution: "480P")
    static let libtvWan720p = VideoQuoteDefinition(id: "libtv-wan-3.0-720p",
                                                   modelID: "wanx3.0",
                                                   title: "Wan 3.0 720P",
                                                   resolution: "720P")
    static let libtvWan1080p = VideoQuoteDefinition(id: "libtv-wan-3.0-1080p",
                                                    modelID: "wanx3.0",
                                                    title: "Wan 3.0 1080P",
                                                    resolution: "1080P")

    static let xiaoyunqueSeedanceDraft480p = VideoQuoteDefinition(
        id: "xiaoyunque-seedance-2.5-draft-480p",
        modelID: "Seedance_2.5_draft",
        title: "Seedance 2.5 Draft 480P",
        resolution: "480P",
        benefitType: "draft",
        resourceID: "cc_biz_video_agent_seedance25_480p",
        ownResourceIDs: ["cc_biz_video_agent_seedance25_draft_480p"])
    static let xiaoyunqueWan480p = VideoQuoteDefinition(
        id: "xiaoyunque-wan-3.0-480p",
        modelID: "wan3.0",
        title: "Wan 3.0 480P",
        resolution: "480P",
        resourceID: "cc_biz_video_agent_wan3_480p")
    static let xiaoyunqueWan720p = VideoQuoteDefinition(
        id: "xiaoyunque-wan-3.0-720p",
        modelID: "wan3.0",
        title: "Wan 3.0 720P",
        resolution: "720P",
        resourceID: "cc_biz_video_agent_wan3_720p")
    static let xiaoyunqueWan1080p = VideoQuoteDefinition(
        id: "xiaoyunque-wan-3.0-1080p",
        modelID: "wan3.0",
        title: "Wan 3.0 1080P",
        resolution: "1080P",
        resourceID: "cc_biz_video_agent_wan3_1080p")

    static let libtv: [VideoQuoteDefinition] = [libtvSeedance480p, libtvWan480p, libtvWan720p, libtvWan1080p]
    static let xiaoyunque: [VideoQuoteDefinition] = [xiaoyunqueSeedanceDraft480p, xiaoyunqueWan480p,
                                                     xiaoyunqueWan720p, xiaoyunqueWan1080p]
}

// MARK: - 文案与脱敏

enum VideoComputeText {
    static let textLimit = 200
    static let libtvNote = "按官方试算价 5 秒样本折算；不含参考视频/音频等附加消耗；试算不扣积分。"
    static let xiaoyunqueNote = "积分与价目来自小云雀官方只读接口；更新日期按近两月订阅发放推断，仅供参考。"

    static func points(_ value: Double?) -> String {
        guard let value, value.isFinite else { return "—" }
        let rounded = value.rounded()
        let formatter = NumberFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.numberStyle = .decimal
        formatter.usesGroupingSeparator = true
        formatter.groupingSize = 3
        formatter.groupingSeparator = ","
        formatter.maximumFractionDigits = abs(value - rounded) < 0.05 ? 0 : 1
        return formatter.string(from: NSNumber(value: value)) ?? String(format: "%.0f", value)
    }

    static func minutes(_ value: Double?) -> String {
        guard let value, value.isFinite, value >= 0 else { return "—" }
        return String(format: "%.1f", locale: Locale(identifier: "en_US_POSIX"), value)
    }

    static func rate(_ value: Double?) -> String {
        guard let value, value.isFinite, value > 0 else { return "—" }
        let rounded = value.rounded()
        if abs(value - rounded) < 0.05 {
            return "\(Int(rounded))/秒"
        }
        return String(format: "%.1f/秒", locale: Locale(identifier: "en_US_POSIX"), value)
    }

    /// 上海时区的到期时刻，精确到分钟。
    static func expires(_ date: Date?) -> String {
        guard let date else { return "到期时间未知" }
        return stamped(date, format: "yyyy-MM-dd HH:mm")
    }

    /// 上海时区、精确到秒的时间戳；卡片上的到期 / 更新行用它。
    static func dateTime(_ date: Date?) -> String {
        guard let date else { return "时间未知" }
        return stamped(date, format: "yyyy-MM-dd HH:mm:ss")
    }

    /// 积分更新日期；读不到就写「更新日期未知」，不猜。
    static func update(_ date: Date?) -> String {
        guard let date else { return "更新日期未知" }
        return stamped(date, format: "yyyy-MM-dd HH:mm:ss")
    }

    private static func stamped(_ date: Date, format: String) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = TimeZone(identifier: "Asia/Shanghai") ?? .current
        formatter.dateFormat = format
        return formatter.string(from: date)
    }

    /// 到期 / 更新倒计时，精确到秒。视图每秒重算一次，数据来源仍是采样快照。
    /// ≥ 1 天：「剩 X天 HH:MM:SS」；不足 1 天：「剩 HH:MM:SS」；过期：「已过期」；未知：「到期时间未知」。
    static func countdown(to date: Date?, now: Date) -> String {
        guard let date else { return "到期时间未知" }
        let interval = date.timeIntervalSince(now)
        guard interval.isFinite else { return "到期时间未知" }
        guard interval > 0 else { return "已过期" }
        let total = Int(interval)
        let days = total / 86_400
        let hours = (total % 86_400) / 3_600
        let minutes = (total % 3_600) / 60
        let seconds = total % 60
        let clock = String(format: "%02d:%02d:%02d", hours, minutes, seconds)
        return days > 0 ? "剩 \(days)天 \(clock)" : "剩 \(clock)"
    }

    /// 兼容旧调用名：到期倒计时。
    static func countdown(expiresAt: Date?, now: Date) -> String { countdown(to: expiresAt, now: now) }

    /// 24 小时内标红，正常到期提示用橙色，已过期也用红色。
    static func expiryIsUrgent(_ expiresAt: Date?, now: Date) -> Bool {
        guard let expiresAt else { return false }
        return expiresAt.timeIntervalSince(now) <= 24 * 3_600
    }

    /// 模型 / 客户端自己的文本兜底：本机路径与凭据形状一律替换，避免上游意外带出。
    static func sanitize(_ value: String, limit: Int = VideoComputeText.textLimit) -> String {
        var out = value.trimmingCharacters(in: .whitespacesAndNewlines)
        for marker in ["/Users/", "/Volumes/", "~/"] where out.contains(marker) {
            out = "[已脱敏路径]"
            break
        }
        for secret in ["Bearer ", "api_key=", "apiKey=", "API_KEY=", "token=", "access_token=",
                       "cookie=", "Cookie:", "sessionid=", "uid=", "userid=", "nickname=", "avatar=",
                       "email=", "Authorization:", "sk-"] where out.contains(secret) {
            out = "[已脱敏]"
            break
        }
        if out.count > limit { out = String(out.prefix(limit)) + "…" }
        return out
    }
}

// MARK: - JSON payload

/// CLI / HTTP / MCP 共用的纯 payload 构造。ReadOnlyPayloads 只负责再套一层递归脱敏。
/// schemaVersion 2：平台从「LibTV + 本机缓存探针」换成「LibTV + 小云雀官方接口」，
/// 去掉了 `localBalance*` / `running`，积分余额新增 `nextUpdateAt` 与推断标记。
enum VideoComputePayload {
    static let schemaVersion = 2

    static func build(_ snapshot: VideoComputeSnapshot, now: Date) -> [String: Any] {
        ["ok": true,
         "schemaVersion": schemaVersion,
         "generatedAt": epoch(snapshot.generatedAt),
         "lastAttemptAt": epoch(snapshot.lastAttemptAt),
         "readOnly": true,
         "platformCount": snapshot.platforms.count,
         "platforms": snapshot.platforms.map { platformJSON($0, now: now) }]
    }

    /// `status.videoCompute` 只放精简摘要，避免 status 响应被完整数组撑大。
    static func summary(_ snapshot: VideoComputeSnapshot, now: Date) -> [String: Any] {
        ["ok": true,
         "schemaVersion": schemaVersion,
         "generatedAt": epoch(snapshot.generatedAt),
         "lastAttemptAt": epoch(snapshot.lastAttemptAt),
         "readOnly": true,
         "platforms": snapshot.platforms.map { platformSummaryJSON($0, now: now) }]
    }

    private static func platformJSON(_ platform: VideoPlatformReading, now: Date) -> [String: Any] {
        var item: [String: Any] = [
            "id": platform.id,
            "title": VideoComputeText.sanitize(platform.title),
            "kind": platform.kind.rawValue,
            "state": platform.state.name,
            "quotes": platform.quotes.map(quoteJSON),
        ]
        if let message = platform.message ?? platform.state.message {
            item["message"] = VideoComputeText.sanitize(message)
        }
        if let plan = platform.plan { item["plan"] = VideoComputeText.sanitize(plan) }
        if let balance = platform.balance { item["balance"] = balanceJSON(balance, now: now) }
        if let note = platform.note { item["note"] = VideoComputeText.sanitize(note) }
        return item
    }

    private static func platformSummaryJSON(_ platform: VideoPlatformReading, now: Date) -> [String: Any] {
        var item: [String: Any] = [
            "id": platform.id,
            "title": VideoComputeText.sanitize(platform.title),
            "kind": platform.kind.rawValue,
            "state": platform.state.name,
        ]
        if let message = platform.message ?? platform.state.message {
            item["message"] = VideoComputeText.sanitize(message)
        }
        if let plan = platform.plan { item["plan"] = VideoComputeText.sanitize(plan) }
        if let points = platform.balance?.points {
            item["points"] = number(points)
            item["balanceText"] = VideoComputeText.points(points)
        }
        if let expiresAt = platform.balance?.expiresAt {
            item["expiresAt"] = epoch(expiresAt)
            item["expiresText"] = VideoComputeText.expires(expiresAt)
            item["countdownText"] = VideoComputeText.countdown(to: expiresAt, now: now)
        }
        // 下次更新日期：LibTV 是官方值，小云雀是推断值，读端靠 updateIsEstimated 区分。
        if let nextUpdateAt = platform.balance?.nextUpdateAt {
            item["nextUpdateAt"] = epoch(nextUpdateAt)
            item["updateText"] = VideoComputeText.update(nextUpdateAt)
            item["updateCountdownText"] = VideoComputeText.countdown(to: nextUpdateAt, now: now)
            item["updateIsEstimated"] = platform.balance?.updateIsEstimated == true
        }
        // 摘要仍保留「还能跑多少分钟」这一核心信息，但不展开完整报价字段。
        item["quotes"] = platform.quotes.map { quote in
            ["id": quote.id,
             "title": VideoComputeText.sanitize(quote.title),
             "resolution": quote.resolution,
             "pointsPerSecond": number(quote.pointsPerSecond),
             "minutesText": VideoComputeText.minutes(quote.minutesRemaining)]
        }
        return item
    }

    private static func quoteJSON(_ quote: VideoModelQuote) -> [String: Any] {
        var item: [String: Any] = [
            "id": quote.id,
            "modelID": quote.modelID,
            "title": VideoComputeText.sanitize(quote.title),
            "resolution": quote.resolution,
            "pointsPerSecond": number(quote.pointsPerSecond),
            "sampleDurationSeconds": quote.sampleDurationSeconds,
            "sampleCost": number(quote.sampleCost),
            "minutesRemaining": number(quote.minutesRemaining),
            "minutesText": VideoComputeText.minutes(quote.minutesRemaining),
        ]
        if let failure = quote.failureText { item["error"] = failure }
        return item
    }

    private static func balanceJSON(_ balance: VideoBalance, now: Date) -> [String: Any] {
        var item: [String: Any] = [
            "points": number(balance.points),
            "memberPoints": number(balance.memberPoints),
            "bonusPoints": number(balance.bonusPoints),
            "expiresAt": epoch(balance.expiresAt),
            "nextResetAt": epoch(balance.nextResetAt),
            "expiresText": VideoComputeText.expires(balance.expiresAt),
        ]
        // 下次更新：LibTV 取官方 nextResetAt（estimated = false），
        // 小云雀取按近两月发放推算的时间（estimated = true），读不到就是 null。
        item["nextUpdateAt"] = epoch(balance.nextUpdateAt)
        item["updateIsEstimated"] = balance.updateIsEstimated
        item["updateText"] = VideoComputeText.update(balance.nextUpdateAt)
        item["updateCountdownText"] = balance.nextUpdateAt.map {
            VideoComputeText.countdown(to: $0, now: now) as Any
        } ?? NSNull()
        return item
    }

    /// 整数值输出为 Int，小数保留 Double；nil 是真 null，不是 0。
    static func number(_ value: Double?) -> Any {
        guard let value, value.isFinite else { return NSNull() }
        if value.rounded() == value, abs(value) < 1e15 { return Int(value) }
        return value
    }

    static func epoch(_ date: Date?) -> Any {
        guard let date else { return NSNull() }
        return Int(date.timeIntervalSince1970.rounded())
    }
}
