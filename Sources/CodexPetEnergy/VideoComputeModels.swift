import Foundation

// 视频算力：与编程账户完全分开的只读模块。
// 本文件只用 Foundation，方便 scripts/test-video-compute.sh 用 swiftc 单独编译做 fixture 测试。
// 视频平台不进入 BalanceProvider.allCases、编程账户余量、换号建议或 Mini 紧凑栏布局。

enum VideoPlatformKind: String, Equatable, CaseIterable {
    case libtv
    case xiaoyunque
    case xinpianchang

    var officialURL: URL {
        switch self {
        case .libtv: URL(string: "https://www.liblib.tv/")!
        case .xiaoyunque: URL(string: "https://www.xiaoyunque.com/home")!
        case .xinpianchang: URL(string: "https://aigc.xinpianchang.com/")!
        }
    }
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
    var membershipEndDay: String? = nil
    /// 官网流水只支持按日推算，不为倒计时虚构精确时间。
    var estimatedUpdateDay: String? = nil
}

struct VideoPlatformReading: Identifiable, Equatable {
    static let libtvID = "libtv"
    static let xiaoyunqueID = "xiaoyunque"
    static let xinpianchangID = "xinpianchang"
    static let libtvTitle = "LibTV（LiveTV）"
    static let xiaoyunqueTitle = "小云雀"
    static let xinpianchangTitle = "新片场 AIGC"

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
    /// 仅指本次运行期间此平台成功读取余额的时间。
    var lastSuccessAt: Date? = nil
    var hasPartialFailure = false
    var webVerifiedAt: Date? = nil

    var needsRecovery: Bool {
        state.message != nil || hasPartialFailure || (state.isUsable && quotes.contains { !$0.hasRate })
    }

    func withState(_ state: VideoComputeState) -> Self {
        var copy = self
        copy.state = state
        return copy
    }

    /// 仅成功读取且尚未到期的余额用于实时提醒和预算。
    func currentPoints(at now: Date = Date()) -> Double? {
        guard state.isUsable, let points = balance?.points, points.isFinite, points >= 0,
              balance?.expiresAt.map({ $0 > now }) != false else { return nil }
        return points
    }

    var personalConversion: VideoCreditConversion? = nil

    static func alert(for id: String, personal: VideoCreditConversion?) -> CreditAlert? {
        switch id {
        case libtvID: return CreditAlert(below: 5_000)
        case xiaoyunqueID: return CreditAlert(below: 1_500)
        default:
            guard let ratio = personal ?? VideoPlatformReferencePrice.forPlatform(id)?.ratio else { return nil }
            return CreditAlert(paidCNY: ratio.paidCNY, points: ratio.receivedCredits)
        }
    }
    var pointsAlert: CreditAlert? { Self.alert(for: kind.rawValue, personal: personalConversion) }
    func hasLowPoints(at now: Date = .now) -> Bool {
        pointsAlert?.isLow(currentPoints(at: now)) == true
    }

    var pointsText: String {
        let text = VideoComputeText.points(balance?.points)
        return pointsAlert?.display(text, amount: balance?.points) ?? text
    }
    var balanceUnit: String { kind == .xinpianchang ? "创作币" : "积分" }
    var expiresText: String { VideoComputeText.expires(balance?.expiresAt) }
    var updateText: String { balance?.estimatedUpdateDay ?? VideoComputeText.update(balance?.nextUpdateAt) }

    // MARK: 侧边条（rail）用的短标签与三态文案

    /// rail 一行只有约 112 pt 名字宽，全称「LibTV（LiveTV）」会被截断，这里给短标题。
    var railTitle: String {
        switch kind {
        case .libtv: "LibTV"
        case .xiaoyunque: "小云雀"
        case .xinpianchang: "新片场"
        }
    }

    /// rail 数值列：ok / stale 用完整积分（与 help、总览卡同一口径，不做 K / M 缩写），
    /// 其余状态给固定短词。任何状态都不填 0；读不到数值就是「—」。
    var railValueText: String {
        switch state {
        case .loading: "…"
        case .failed: railFailureText
        case .unconfigured: "没充值"
        case .ok, .stale: pointsText
        }
    }

    /// 侧栏只有约 148 pt 宽，「失败」说不清下一步。这里把已能复现的原因压成
    /// 四个字以内的短词；完整错误码、建议、上次成功与单源重试仍留在 help 和总览卡。
    /// 认不出的原因继续用中性的「失败」，不猜成登录问题。
    var railFailureText: String {
        guard case .failed(let message) = state else { return "失败" }
        let text = message.lowercased()
        if text.contains("ret=1015") || text.contains("会话") { return "会话异常" }
        if text.contains("upstream_error") || text.contains("服务返回异常")
            || text.contains("服务忙") || text.contains("服务异常") { return "服务异常" }
        if text.contains("超时") { return "超时" }
        if text.contains("登录") || text.contains("凭据") { return "需登录" }
        return "失败"
    }

    /// 侧栏只列积分相关日期，会员有效期不占行。
    /// 读取失败 / 未配置时不再写「积分到期 未取得」，改成「上次成功 …」——
    /// 定期检查里更有用的是「多久没成功了」，而不是一串未取得。
    var railDateLines: [String] {
        if !showsData {
            return lastSuccessAt.map { ["上次成功 " + VideoComputeText.railDate($0)] } ?? []
        }
        if kind == .xinpianchang {
            return webVerifiedAt.map { ["官网核对 " + VideoComputeText.railDate($0)] } ?? []
        }
        let snapshotBalance = balance
        let stale = state.name == "stale" ? "旧·" : ""
        var lines: [String] = []
        if let expiry = snapshotBalance?.expiresAt {
            lines.append(stale + "积分到期 " + VideoComputeText.railDate(expiry))
        }
        if let update = snapshotBalance?.nextUpdateAt {
            let label = snapshotBalance?.updateIsEstimated == true ? "预计更新 " : "额度更新 "
            lines.append(stale + label + VideoComputeText.railDate(update))
        } else if let day = snapshotBalance?.estimatedUpdateDay {
            lines.append(stale + "预计更新 " + day)
        } else if kind == .xiaoyunque {
            lines.append(stale + "额度更新 待确认")
        }
        return lines
    }

    /// 说明文案的明细段，help 与无障碍共用一份，避免两处口径漂移。
    /// 缺字段就少一段：没有到期时间就不写，不猜。
    var railDetailParts: [String] {
        switch state {
        case .loading: return ["正在读取"]
        case .unconfigured(let message):
            var parts = ["未配置（\(VideoComputeText.sanitize(message))）"]
            if let last = lastSuccessAt { parts.append("上次成功 \(VideoComputeText.dateTime(last))") }
            return parts
        case .failed(let message):
            var parts = ["读取失败（\(VideoComputeText.sanitize(message))）"]
            if let last = lastSuccessAt { parts.append("上次成功 \(VideoComputeText.dateTime(last))") }
            return parts
        case .ok, .stale:
            var parts = ["当前\(balanceUnit) \(pointsText)"]
            if let day = balance?.estimatedUpdateDay { parts.append("预计更新 " + day + "（根据官网近两月订阅发放推算）") }
            if let webVerifiedAt { parts.append("官网核对 " + VideoComputeText.railDate(webVerifiedAt) + "，非实时余额") }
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
        var parts = ["视频算力 · \(railTitle)"] + railDetailParts
        if let amount = currentPoints(), let alert = pointsAlert {
            if let estimate = alert.estimateText(amount) { parts.append(estimate) }
            else { parts.append("低于 \(Int(alert.threshold)) 积分标红") }
        }
        return parts.joined(separator: "，") + "。单击查看总览"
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
         VideoPlatformReading(id: xiaoyunqueID, title: xiaoyunqueTitle, kind: .xiaoyunque, state: .loading),
         VideoPlatformReading(id: xinpianchangID, title: xinpianchangTitle,
                              kind: .xinpianchang, state: .loading)]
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
    var xinpianchang: VideoPlatformReading? { platform(VideoPlatformReading.xinpianchangID) }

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

    /// 仅在这一档收到有效官方报价时记录本机采集时间。
    var quotedAt: Date? = nil

    var hasRate: Bool { pointsPerSecond.map { $0.isFinite && $0 > 0 } == true }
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
    var quotesWithSoundControl: Bool = true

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
                                                        title: "Seedance 2.5 样片 480P",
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

    // 官方 libtv model search -t video 与逐模型 schema 核对的文生视频档。
    // 仅列支持 16:9、5 秒及明确分辨率的组合。每档金额仍由当次官方试算给出。
    static let libtv: [VideoQuoteDefinition] = {
        let tiers: [(key: String, name: String, resolutions: [String], soundControl: Bool)] = [
            ("star-video2.5-flash", "Seedance 2.5 Flash", ["480p", "720p"], true),
            ("star-video2.5", "Seedance 2.5", ["480p", "720p", "1080p", "4k"], true),
            ("magi-2", "MAGI-2", ["1080p"], false),
            ("kling-v4", "Kling 4.0", ["720p", "1080p", "4k"], false),
            ("kling-v4-flash", "Kling 4.0 Flash", ["720p"], false),
            ("wanx3.0-prime", "Wan 3.0 Prime", ["480P", "720P", "1080P"], true),
            ("happy-horse-1.1", "Happy Horse 1.1", ["720P", "1080P"], false),
            ("happy-horse-1", "Happy Horse 1.0", ["720P", "1080P"], false),
            ("wanx2.7-video", "Wan 2.7", ["720P", "1080P"], false),
            ("wanxiang-v2-6", "Wan 2.6", ["720P", "1080P"], true),
            ("midjourney-video", "Style Video", ["480P", "720P"], false),
            ("wanxiang-plus", "Wan 2.2", ["480P", "720P"], false),
            ("wanxiang-preview", "Wan 2.5", ["480P", "720P", "1080P"], true),
            ("pixverse-v5.5", "Pixverse V5.5", ["540P", "720P", "1080P"], true),
            ("pixverse-v5", "Pixverse V5", ["540P", "720P", "1080P"], false)
        ]
        return [libtvSeedance480p, libtvWan480p, libtvWan720p, libtvWan1080p] + tiers.flatMap { tier in
            tier.resolutions.map { resolution in
                VideoQuoteDefinition(id: "libtv-\(tier.key)-\(resolution.lowercased())",
                                     modelID: tier.key, title: "\(tier.name) \(resolution.uppercased())",
                                     resolution: resolution, quotesWithSoundControl: tier.soundControl)
            }
        }
    }()
    static let xiaoyunque: [VideoQuoteDefinition] = {
        let official = ["480p", "720p", "1080p", "4k"].map { resolution in
            VideoQuoteDefinition(id: "xiaoyunque-seedance-2.5-standard-\(resolution)", modelID: "Seedance_2.5",
                                 title: "Seedance 2.5 正式 \(resolution.uppercased())", resolution: resolution.uppercased(),
                                 benefitType: "standard", resourceID: "cc_biz_video_agent_seedance25_\(resolution)")
        }
        return [xiaoyunqueSeedanceDraft480p, xiaoyunqueWan480p, xiaoyunqueWan720p, xiaoyunqueWan1080p] + official
    }()
}

// MARK: - 文案与脱敏

enum VideoComputeText {
    static let textLimit = 200
    static let libtvNote = "按官方试算价 5 秒样本折算；不含参考视频/音频等附加消耗；试算不扣积分。"
    static let xiaoyunqueNote = "积分与价目来自小云雀官方只读接口；更新日期按近两月订阅发放推断，仅供参考。"
    static let xinpianchangNote = "创作币余额来自 Shotlab CLI。官方模型试算需要指定画布，当前未绑定报价画布。"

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
        let text = formatter.string(from: NSNumber(value: value)) ?? String(value)
        return text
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

    static func railDate(_ date: Date) -> String {
        stamped(date, format: "yyyy-MM-dd HH:mm")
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
        if let lastSuccessAt = platform.lastSuccessAt { item["lastSuccessAt"] = epoch(lastSuccessAt) }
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
        if let lastSuccessAt = platform.lastSuccessAt { item["lastSuccessAt"] = epoch(lastSuccessAt) }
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
        if let day = platform.balance?.estimatedUpdateDay {
            item["updateText"] = day
            item["updateIsEstimated"] = true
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
            "quotedAt": epoch(quote.quotedAt),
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
        item["updateText"] = balance.estimatedUpdateDay ?? VideoComputeText.update(balance.nextUpdateAt)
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
