import Foundation

struct RateLimitResetCreditsSummary: Codable, Equatable {
    let availableCount: Int
    var availableCountText: String? { availableCount >= 0 ? "\(availableCount) 张" : nil }
    // nil means the server returned only a count; [] means no detail rows.
    let credits: [RateLimitResetCredit]?
}

struct RateLimitResetCredit: Codable, Equatable, Identifiable {
    let id: String
    let resetType: String
    let status: String
    let grantedAt: TimeInterval
    let expiresAt: TimeInterval?
    let title: String?
    let description: String?

    // Only an explicit protocol null confirms that this card does not expire.
    var explicitlyNonExpiring = false

    private enum CodingKeys: String, CodingKey {
        case id, resetType, status, grantedAt, expiresAt, title, description
    }

    // The protocol uses Unix seconds. Reject millisecond values and dates outside
    // the four-digit calendar range before passing them to Foundation.
    var expirationDate: Date? {
        guard let expiresAt, expiresAt.isFinite, expiresAt > 0, expiresAt < 253402300800 else { return nil }
        return Date(timeIntervalSince1970: expiresAt)
    }

    var displayTitle: String {
        if resetType == "codexRateLimits" { return "完全重置" }
        if let title, !title.isEmpty { return title }
        return resetType == "codexRateLimits" ? "完全重置" : "限额重置"
    }

    func expirationText(now: Date = .now) -> String {
        guard let date = expirationDate else { return explicitlyNonExpiring ? "无到期时间" : "到期时间未注明" }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.timeZone = TimeZone(identifier: "Asia/Shanghai")
        formatter.dateFormat = "M月d日 HH:mm"
        let prefix = date <= now ? "已于" : "将于"
        return "\(prefix) \(formatter.string(from: date))（GMT+8）到期"
    }
}

// Ignore a malformed optional expiration without losing the other cards or quota windows.
extension RateLimitResetCredit {
    init(from decoder: Decoder) throws {
        let fields = try decoder.container(keyedBy: CodingKeys.self)
        id = try fields.decode(String.self, forKey: .id)
        resetType = try fields.decode(String.self, forKey: .resetType)
        status = try fields.decodeIfPresent(String.self, forKey: .status) ?? "unknown"
        grantedAt = try fields.decode(TimeInterval.self, forKey: .grantedAt)
        explicitlyNonExpiring = (try? fields.decodeNil(forKey: .expiresAt)) == true
        expiresAt = try? fields.decode(TimeInterval.self, forKey: .expiresAt)
        title = try fields.decodeIfPresent(String.self, forKey: .title)
        description = try fields.decodeIfPresent(String.self, forKey: .description)
    }

    func encode(to encoder: Encoder) throws {
        var fields = encoder.container(keyedBy: CodingKeys.self)
        try fields.encode(id, forKey: .id)
        try fields.encode(resetType, forKey: .resetType)
        try fields.encode(status, forKey: .status)
        try fields.encode(grantedAt, forKey: .grantedAt)
        if explicitlyNonExpiring {
            try fields.encodeNil(forKey: .expiresAt)
        } else {
            try fields.encodeIfPresent(expiresAt, forKey: .expiresAt)
        }
        try fields.encodeIfPresent(title, forKey: .title)
        try fields.encodeIfPresent(description, forKey: .description)
    }
}

struct ResetCreditRailInfo {
    let text: String
    let detail: String
    var urgent = false

    static func make(_ summary: RateLimitResetCreditsSummary?, now: Date) -> Self {
        guard let summary, summary.availableCount >= 0 else {
            return Self(text: "状态未知", detail: "账户尚未返回可用重置卡数量。")
        }
        guard summary.availableCount > 0 else {
            return Self(text: "暂无可用卡", detail: "账户返回的可用重置卡数量为 0。")
        }
        let count = "账户显示可用 \(summary.availableCount) 张。"
        guard let rows = summary.credits, !rows.isEmpty else {
            return Self(text: "暂无明细", detail: count + "当前没有可供核对到期时间的明细。")
        }
        let available = rows.filter { $0.status == "available" }
        let dates = available.compactMap(\.expirationDate)
        if let next = dates.filter({ $0 > now }).min() {
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = TimeZone(identifier: "Asia/Shanghai")!
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.calendar = calendar
            formatter.timeZone = calendar.timeZone
            formatter.dateFormat = calendar.component(.year, from: next) == calendar.component(.year, from: now)
                ? "MM/dd HH:mm" : "yyyy/MM/dd HH:mm"
            let date = formatter.string(from: next)
            let urgent = next.timeIntervalSince(now) <= 24 * 60 * 60
            return Self(text: date, detail: count + "已返回的可用卡明细中，最近的已知到期时间为北京时间 \(date)。", urgent: urgent)
        }
        if available.count == summary.availableCount, available.allSatisfy(\.explicitlyNonExpiring) {
            return Self(text: "无到期时间", detail: count + "账户明确标注这些卡无到期时间。")
        }
        if dates.count < available.count {
            return Self(text: "到期未注明", detail: count + "可用卡明细缺少可显示的到期时间。")
        }
        if rows.allSatisfy({ $0.status == "available" }), dates.count == rows.count {
            return Self(text: "明细已到期", detail: count + "已返回的明细均已到期。")
        }
        return Self(text: "状态待核", detail: count + "当前明细无法确认仍可使用的卡。")
    }
}

/// The server count determines how many rows exist. Missing card metadata stays unknown.
struct ResetCreditRailCards {
    private let summary: RateLimitResetCreditsSummary?
    private let now: Date
    private let cards: [RateLimitResetCredit]
    var count: Int { max(1, summary?.availableCount ?? 0) }

    init(summary: RateLimitResetCreditsSummary?, now: Date) {
        self.summary = summary
        self.now = now
        var seen = Set<String>()
        self.cards = (summary?.credits ?? []).filter {
            $0.status == "available" && seen.insert($0.id).inserted
        }.sorted {
            func category(_ card: RateLimitResetCredit) -> Int {
                guard let expiry = card.expirationDate else { return 1 }
                return expiry > now ? 0 : 2
            }
            return (category($0), $0.expirationDate ?? .distantFuture, $0.id)
                 < (category($1), $1.expirationDate ?? .distantFuture, $1.id)
        }
    }

    func info(at index: Int) -> ResetCreditRailInfo {
        guard let summary, summary.availableCount >= 0 else { return .init(text: "状态未知", detail: "账户尚未返回可用卡数量。") }
        guard summary.availableCount > 0 else { return .init(text: "0 张", detail: "暂无可用重置卡。") }
        guard index >= 0, index < summary.availableCount, cards.indices.contains(index) else {
            return .init(text: "到期待核", detail: "账户只返回了数量，此卡的到期明细待核。")
        }
        let card = cards[index]
        let item = ResetCreditRailInfo.make(.init(availableCount: 1, credits: [card]), now: now)
        return .init(text: item.text, detail: card.displayTitle + " · " + card.expirationText(now: now), urgent: item.urgent)
    }
}
