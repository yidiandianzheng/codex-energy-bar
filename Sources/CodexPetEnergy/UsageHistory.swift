import Foundation

// 数据层移植自 token-monitor 的 daily-history-archive / exporter、
// codeburn 的 daily-cache「永不丢历史」、ccusage 的 CostMode 三态。
// 本文件只依赖 Foundation，不读取任何凭据、会话正文或绝对路径。

/// 每百万 token 的美元单价。价格由调用方从 PricingCatalog 注入；
/// 这里不内置价格表，避免把未核对的数字写进历史归档。
struct UsageHistoryPrice: Equatable {
    let inputMissUSD: Double
    let inputHitUSD: Double
    let outputUSD: Double
}

enum UsageCostEstimator {
    /// 未定价模型返回 nil 而不是 0：UI 必须显示「未定价」，不能显示 $0.00。
    /// 口径沿用 README：缓存输入已包含在 inputTokens 内，不重复相加。
    static func costUSD(inputTokens: Int, outputTokens: Int, cachedInputTokens: Int,
                        price: UsageHistoryPrice?) -> Double? {
        guard let price,
              price.inputMissUSD.isFinite, price.inputHitUSD.isFinite, price.outputUSD.isFinite else { return nil }
        let input = max(0, inputTokens)
        let hit = min(max(0, cachedInputTokens), input)
        let miss = input - hit
        let output = max(0, outputTokens)
        let total = (Double(miss) * price.inputMissUSD
                    + Double(hit) * price.inputHitUSD
                    + Double(output) * price.outputUSD) / 1_000_000
        return total.isFinite ? total : nil
    }
}

/// 一天内某个「来源 × 模型」的累计用量。key 不含路径与账号标识。
struct UsageHistoryObservation: Codable, Equatable {
    var source: String
    var model: String
    var inputTokens: Int
    var outputTokens: Int
    var cachedInputTokens: Int
    var turnCount: Int
    var costUSD: Double?
    var samples: Int
    var updatedAt: Date

    var key: String { "\(source)|\(model)" }
    var totalTokens: Int { inputTokens + outputTokens }

    /// 无缓存数据时返回 nil，绝不返回 0%（token-monitor sessionRows 口径）。
    var cacheHitPercent: Double? {
        let hit = max(0, cachedInputTokens)
        let input = max(0, inputTokens)
        guard hit > 0, input > 0 else { return nil }
        return min(100, Double(min(hit, input)) / Double(input) * 100)
    }

    static func merge(_ lhs: UsageHistoryObservation, _ rhs: UsageHistoryObservation) -> UsageHistoryObservation {
        var result = rhs
        result.inputTokens = lhs.inputTokens + rhs.inputTokens
        result.outputTokens = lhs.outputTokens + rhs.outputTokens
        result.cachedInputTokens = lhs.cachedInputTokens + rhs.cachedInputTokens
        result.turnCount = lhs.turnCount + rhs.turnCount
        result.samples = lhs.samples + rhs.samples
        switch (lhs.costUSD, rhs.costUSD) {
        case let (a?, b?): result.costUSD = a + b
        case let (a?, nil): result.costUSD = a
        case let (nil, b?): result.costUSD = b
        default: result.costUSD = nil
        }
        return result
    }
}

struct UsageHistoryDay: Codable, Equatable {
    var date: String
    var observations: [String: UsageHistoryObservation]

    var totalTokens: Int { observations.values.reduce(0) { $0 + $1.totalTokens } }
    var totalTurns: Int { observations.values.reduce(0) { $0 + $1.turnCount } }
    /// 只要有一个未定价来源，合计就是下界而不是完整成本。
    var hasUnpriced: Bool { observations.values.contains { $0.costUSD == nil } }
    var totalCostUSD: Double { observations.values.compactMap(\.costUSD).reduce(0, +) }
    var sources: [String] { Array(Set(observations.values.map(\.source))).sorted() }
    var models: [String] { Array(Set(observations.values.map(\.model))).sorted() }
}

struct UsageHistoryArchive: Codable, Equatable {
    var schemaVersion: Int
    /// 价格口径变更时递增，便于日后按新价重算而不抹掉历史。
    var pricingRevision: String
    var days: [String: UsageHistoryDay]
    var updatedAt: Date

    static let empty = UsageHistoryArchive(schemaVersion: UsageHistoryStore.schemaVersion,
                                           pricingRevision: UsageHistoryStore.pricingRevision,
                                           days: [:], updatedAt: .distantPast)
    func sortedDays() -> [UsageHistoryDay] {
        days.keys.sorted().compactMap { days[$0] }
    }
}

enum UsageHistoryStore {
    static let schemaVersion = 1
    static let pricingRevision = "pricing-catalog-1"
    static let fileName = "usage-history.json"
    /// 明细保留 730 天（token-monitor 的 quota 日汇总口径）；未来日期一律删除。
    static let retentionDays = 730
    static let timeZone = TimeZone(identifier: "Asia/Shanghai") ?? .current

    /// 必须用上海本地日，不能用 UTC：UTC+8 的 00:00–07:59 会被记到昨天。
    static func dayKey(_ date: Date) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    static func defaultDirectory() -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support")
        return base.appendingPathComponent("CodexPetEnergy", isDirectory: true)
    }

    static func fileURL(directory: URL = defaultDirectory()) -> URL {
        directory.appendingPathComponent(fileName)
    }

    static func load(directory: URL = defaultDirectory()) -> UsageHistoryArchive {
        let url = fileURL(directory: directory)
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let data = try? Data(contentsOf: url),
              let archive = try? decoder.decode(UsageHistoryArchive.self, from: data),
              archive.schemaVersion == schemaVersion else { return .empty }
        return archive
    }

    /// 原子写（.tmp + rename），目录 0700。失败不抛，返回 false 由调用方决定是否提示。
    @discardableResult
    static func save(_ archive: UsageHistoryArchive, directory: URL = defaultDirectory()) -> Bool {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys]
        guard let data = try? encoder.encode(archive) else { return false }
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
                                                    attributes: [.posixPermissions: 0o700])
            // Foundation 的 .atomic 在同卷内自行完成「临时文件 + rename」，
            // 比手工 replaceItemAt 在外部卷 / 沙箱环境下更可靠。
            try data.write(to: fileURL(directory: directory), options: .atomic)
            return true
        } catch { return false }
    }

    /// 把「当日本地累计快照」写入归档。来源是累计值，因此同 key 覆盖而不是累加，
    /// 避免每 30 秒轮询一次就把当日 Token 翻倍。跨天只新增新键，绝不整本清零。
    static func capture(_ observations: [UsageHistoryObservation], now: Date = Date(),
                        directory: URL = defaultDirectory()) -> UsageHistoryArchive {
        let archive = updating(load(directory: directory), observations: observations, now: now)
        save(archive, directory: directory)
        return archive
    }

    static func updating(_ previous: UsageHistoryArchive, observations: [UsageHistoryObservation],
                         now: Date) -> UsageHistoryArchive {
        var archive = previous
        let key = dayKey(now)
        var day = archive.days[key] ?? UsageHistoryDay(date: key, observations: [:])
        for observation in observations {
            guard observation.source.isEmpty == false, observation.totalTokens >= 0 else { continue }
            var value = observation
            value.updatedAt = now
            day.observations[value.key] = value
        }
        day.date = key
        archive.days[key] = day
        archive.schemaVersion = schemaVersion
        archive.updatedAt = now
        prune(&archive, now: now)
        return archive
    }

    static func prune(_ archive: inout UsageHistoryArchive, now: Date = Date()) {
        let today = dayKey(now)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        guard let cutoff = calendar.date(byAdding: .day, value: -retentionDays,
                                         to: calendar.startOfDay(for: now)) else { return }
        let cutoffKey = dayKey(cutoff)
        archive.days = archive.days.filter { key, _ in key <= today && key >= cutoffKey }
    }

    static func series(_ archive: UsageHistoryArchive, days: Int = 30, now: Date = Date()) -> [UsageHistoryDay] {
        let all = archive.sortedDays()
        return Array(all.suffix(max(1, days)))
    }
}

/// 纯序列化导出层：函数签名里没有 devices / limits / 凭据 / 路径，
/// 从类型上就隔离了隐私数据（移植自 token-monitor/src/shared/exporter.js）。
enum UsageHistoryExport {
    static let csvColumns = ["date", "source", "model", "input_tokens", "output_tokens",
                             "cache_read_tokens", "total_tokens", "cost_usd", "turns"]

    static func jsonData(_ archive: UsageHistoryArchive) -> Data? {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try? encoder.encode(archive)
    }

    static func csvText(_ archive: UsageHistoryArchive) -> String {
        var lines: [String] = [csvColumns.joined(separator: ",")]
        for day in archive.sortedDays() {
            for observation in day.observations.values.sorted(by: { $0.key < $1.key }) {
                let cells: [String] = [
                    day.date, observation.source, observation.model,
                    String(observation.inputTokens), String(observation.outputTokens),
                    String(observation.cachedInputTokens), String(observation.totalTokens),
                    observation.costUSD.map { String(format: "%.8f", $0) } ?? "",
                    String(observation.turnCount),
                ]
                lines.append(cells.map(csvCell).joined(separator: ","))
            }
        }
        // UTF-8 BOM + RFC 4180 CRLF，Excel / Numbers 直接打开不乱码。
        return "\u{FEFF}" + lines.joined(separator: "\r\n") + "\r\n"
    }

    /// 防 CSV 公式注入：以 = + - @ 开头的文本前置单引号。
    static func csvCell(_ raw: String) -> String {
        var value = raw
        if let first = value.first, "=+-@".contains(first) { value = "'" + value }
        let needsQuote = value.contains(",") || value.contains("\"") || value.contains("\n") || value.contains("\r")
        if needsQuote { value = "\"" + value.replacingOccurrences(of: "\"", with: "\"\"") + "\"" }
        return value
    }
}
