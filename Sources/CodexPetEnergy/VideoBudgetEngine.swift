import Foundation

struct VideoPriceEntry: Codable, Equatable, Identifiable {
    var platform: String
    var model: String
    var resolution: String
    var basis: String
    var rate: Double
    var clipSeconds: Int?
    var effectiveDate: String

    private static func key(_ fields: [String]) -> String {
        fields.map { "\($0.utf8.count):\($0)" }.joined()
    }

    fileprivate static func normalized(_ value: String) -> String {
        value.split(whereSeparator: \.isWhitespace).joined(separator: " ")
            .lowercased().precomposedStringWithCanonicalMapping
    }

    fileprivate var schedule: String {
        Self.key([platform, model, resolution, basis, clipSeconds.map(String.init) ?? ""].map(Self.normalized))
    }

    var id: String { Self.key([schedule, Self.normalized(effectiveDate)]) }
}

struct VideoBudgetRow: Identifiable {
    let id: String
    let platform: String
    let platformID: String
    let unitRate: Double?
    let billingBasis: String
    let quotedAt: Date?
    let clipSeconds: Int?
    let model: String
    let resolution: String
    let unit: String
    let source: String
    let currentBalance: Double?
    let perClip: Double?
    let firstRound: Double?
    let remaining: Double?
    let redoCount: Int?
    let note: String?
}

enum VideoBudgetEngine {
    static func rows(snapshot: VideoComputeSnapshot, imported: [VideoPriceEntry], count: Int,
                     seconds: Int, resolution: String, now: Date = Date()) -> [VideoBudgetRow] {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "Asia/Shanghai")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.dateFormat = "yyyy-MM-dd"
        formatter.isLenient = false
        let today = formatter.string(from: now)
        let res = VideoPriceEntry.normalized(resolution)
        var active: [String: VideoPriceEntry] = [:]
        var dateValidity: [String: Bool] = [:]
        for entry in imported where res == "all" || VideoPriceEntry.normalized(entry.resolution) == res {
            let date = entry.effectiveDate
            guard date <= today else { continue }
            if dateValidity[date] == nil {
                dateValidity[date] = formatter.date(from: date).map { formatter.string(from: $0) == date } ?? false
            }
            guard dateValidity[date] == true else { continue }
            let schedule = entry.schedule
            if let previous = active[schedule], previous.effectiveDate > date { continue }
            active[schedule] = entry
        }

        var result: [VideoBudgetRow] = []
        for fallback in VideoPlatformReading.loading {
            let platform = snapshot.platform(fallback.id) ?? fallback
            let hasExpired = platform.balance?.expiresAt.map { $0 <= now } ?? false
            let currentBalance = platform.currentPoints(at: now)
            let balance = decimal(currentBalance)
            let quotes = platform.quotes.filter { res == "all" || VideoPriceEntry.normalized($0.resolution) == res }
            var officialNames: [String: Set<String>] = [:]
            var platformRows: [VideoBudgetRow] = []
            func add(_ id: String, _ model: String, _ source: String, _ cost: Decimal?, _ note: String?,
                     spec: String, rate: Double? = nil, basis: String = "second", at: Date? = nil, length: Int? = nil) {
                let price = cost.flatMap { !$0.isNaN && $0 > 0 && seconds > 0 ? $0 : nil }
                let total = price.flatMap { count > 0 ? $0 * Decimal(count) : nil }
                let remainder = total.flatMap { total in balance.map { $0 - total } }
                let redo = wholeRedos(remainder, price)
                var hints = [note].compactMap { $0 }
                if balance == nil {
                    hints.append(hasExpired ? "余额已到期，待刷新" : "当前余额待确认")
                }
                if total?.isNaN == true || remainder?.isNaN == true ||
                    (remainder != nil && price != nil && redo == nil) {
                    hints.append("计算超出范围")
                }
                platformRows.append(VideoBudgetRow(id: id, platform: platform.railTitle, platformID: platform.id,
                    unitRate: rate, billingBasis: basis, quotedAt: at, clipSeconds: length, model: model,
                    resolution: spec, unit: platform.balanceUnit, source: source,
                    currentBalance: currentBalance, perClip: number(price), firstRound: number(total), remaining: number(remainder),
                    redoCount: redo, note: hints.isEmpty ? nil : hints.joined(separator: "；")))
            }
            for quote in quotes {
                let rate = decimal(quote.pointsPerSecond)
                let usable = rate.map { $0 > 0 } == true && quote.failureReason == nil
                let draftTitle = quote.modelID.lowercased().contains("draft") && !quote.title.lowercased().contains("draft")
                let names = aliases(quote, implicitDraft: draftTitle)
                // A balance fetch can fail independently of a successful quote fetch.
                let verified: Bool
                switch platform.state {
                case .ok: verified = true
                case .failed: verified = quote.quotedAt != nil
                case .stale, .loading, .unconfigured: verified = false
                }
                let current = usable && verified
                if current { officialNames[VideoPriceEntry.normalized(quote.resolution), default: []].formUnion(names) }
                let sample = platform.kind == .libtv
                let origin = sample ? "官方试算（\(quote.sampleDurationSeconds) 秒样本估算）" : "官方价目"
                let source: String
                if case .stale = platform.state { source = origin + "（旧报价，当前未核实）" }
                else { source = verified ? origin : origin + "（当前未核实）" }
                let note = usable ? nil : (quote.failureReason ?? "官方报价待确认")
                let title = draftTitle ? quote.title + "（Draft）" : quote.title
                add("official:" + platform.id + ":" + quote.id, title, source, current ? rate.map { $0 * Decimal(seconds) } : nil, note,
                    spec: quote.resolution, rate: usable ? quote.pointsPerSecond : nil, at: quote.quotedAt)
            }
            let local = active.values.filter { VideoPriceEntry.normalized($0.platform) == platform.id }
                .sorted { ($0.model, $0.basis, $0.clipSeconds ?? 0, $0.id) < ($1.model, $1.basis, $1.clipSeconds ?? 0, $1.id) }
            for entry in local {
                guard officialNames[VideoPriceEntry.normalized(entry.resolution)]?.contains(alias(entry.model)) != true else { continue }
                let perSecond = entry.basis == "second"
                let source = "导入价目 · \(entry.effectiveDate) · " + (perSecond ? "按秒" : "按条")
                let cost: Decimal?
                let note: String?
                if let rate = decimal(entry.rate), rate > 0, perSecond {
                    cost = rate * Decimal(seconds)
                    note = nil
                } else if entry.basis == "clip", let length = entry.clipSeconds, length > 0, length != seconds {
                    cost = nil
                    note = "此价仅适用于 \(length) 秒/条"
                } else if entry.basis == "clip", entry.clipSeconds == seconds, seconds > 0,
                          let rate = decimal(entry.rate), rate > 0 {
                    cost = rate
                    note = nil
                } else {
                    cost = nil
                    note = "报价字段待确认"
                }
                add("import:" + entry.id, entry.model, source, cost, note, spec: entry.resolution,
                    rate: decimal(entry.rate).map { $0 > 0 } == true ? entry.rate : nil, basis: entry.basis, length: entry.clipSeconds)
            }
            if platformRows.isEmpty {
                add("missing:" + platform.id + ":" + res, "暂无报价", "待补充", nil, res == "all" ? "暂无已生效价目" : "当前分辨率暂无已生效价目",
                    spec: res == "all" ? "—" : resolution)
            }
            if res == "all" {
                platformRows.sort { ($0.model, $0.resolution, $0.id) < ($1.model, $1.resolution, $1.id) }
            }
            result += platformRows
        }
        return result
    }

    private static func alias(_ text: String) -> String {
        VideoPriceEntry.normalized(text).filter { !$0.isWhitespace && $0 != "_" && $0 != "-" }
    }

    private static func aliases(_ quote: VideoModelQuote, implicitDraft: Bool) -> Set<String> {
        let title = alias(quote.title)
        let res = alias(quote.resolution)
        let model = !res.isEmpty && title.hasSuffix(res) ? String(title.dropLast(res.count)) : title
        if implicitDraft {
            // The LibTV display name omits the Draft tier carried in its official model identifier.
            return [alias(quote.modelID), model + "draft", model + "draft" + res]
        }
        return [alias(quote.modelID), title, model]
    }

    // Convert the shortest round-trip spelling so prices such as 0.1 retain their decimal meaning.
    private static func decimal(_ value: Double?) -> Decimal? {
        guard let value, value.isFinite, value >= 0,
              let result = Decimal(string: String(value), locale: Locale(identifier: "en_US_POSIX")),
              !result.isNaN, result >= 0, value == 0 || result > 0 else { return nil }
        return result
    }

    private static func number(_ value: Decimal?) -> Double? {
        guard let value, !value.isNaN else { return nil }
        return NSDecimalNumber(decimal: value).doubleValue
    }

    private static func wholeRedos(_ remainder: Decimal?, _ price: Decimal?) -> Int? {
        guard let remainder, !remainder.isNaN, let price, price > 0 else { return nil }
        guard remainder > 0 else { return 0 }
        var ratio = remainder / price
        guard !ratio.isNaN else { return nil }
        var whole = Decimal()
        NSDecimalRound(&whole, &ratio, 0, .down)
        guard whole <= Decimal(Int.max) else { return nil }
        return NSDecimalNumber(decimal: whole).intValue
    }
}
