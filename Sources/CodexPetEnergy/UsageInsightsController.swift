import Foundation

// 把「瞬时读数」变成「时序数据」的协调层。
// 对标 quotabar 的 use_quota_forecasts / CodexBar 的 UsageStore，
// 但补上两家都缺的持久化：读数序列与每日归档都落盘，重启后预测可继续。

private enum QuotaHistoryStore {
    static let fileName = "quota-history.json"
    static func fileURL(_ directory: URL) -> URL { directory.appendingPathComponent(fileName) }
    static func load(_ directory: URL) -> [String: [QuotaForecastSample]] {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let data = try? Data(contentsOf: fileURL(directory)),
              let stored = try? decoder.decode([String: [QuotaForecastSample]].self, from: data) else { return [:] }
        return stored
    }
    static func save(_ history: [String: [QuotaForecastSample]], _ directory: URL) {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys]
        guard let data = try? encoder.encode(history) else { return }
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
                                                  attributes: [.posixPermissions: 0o700])
        try? data.write(to: fileURL(directory), options: .atomic)
    }
}

/// 余额账户的读数序列单独存放：¥ 金额绝不能混进百分比窗口序列，
/// 否则「没有额度窗口」会被算成「已用 0%」。只含采样时刻与金额。
private enum BalanceHistoryStore {
    static let fileName = "balance-history.json"
    static func fileURL(_ directory: URL) -> URL { directory.appendingPathComponent(fileName) }
    static func load(_ directory: URL) -> [String: [QuotaBalanceSample]] {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let data = try? Data(contentsOf: fileURL(directory)),
              let stored = try? decoder.decode([String: [QuotaBalanceSample]].self, from: data) else { return [:] }
        return stored
    }
    static func save(_ history: [String: [QuotaBalanceSample]], _ directory: URL) {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys]
        guard let data = try? encoder.encode(history) else { return }
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
                                                  attributes: [.posixPermissions: 0o700])
        try? data.write(to: fileURL(directory), options: .atomic)
    }
}

final class UsageInsightsController {
    private let persists: Bool
    private let directory: URL
    private let persistenceQueue = DispatchQueue(label: "codex.pet.energy.usage-history", qos: .utility)
    private var history: [String: [QuotaForecastSample]]
    private var balanceSamples: [String: [QuotaBalanceSample]]
    private var archive: UsageHistoryArchive
    /// 同一份读数只采样一次：账户 5 分钟刷新、界面 15 秒 tick，不能把界面心跳当新样本。
    private var lastSampleAt: [String: Date] = [:]
    private var lastBalanceSampleAt: [String: Date] = [:]
    private var previousUsed: [String: Double]?
    private var lastArchiveCapture: Date?
    private var lastAlertAt: [String: Date] = [:]
    private var windowTitles: [String: String] = [:]
    /// 窗口长度按 key 记住：读数过期后节奏仍按原窗口长度算，不退回 5 小时假设。
    private var windowLengths: [String: TimeInterval] = [:]
    private var accountTitles: [String: String] = [:]
    private var lastSummaries: [QuotaAccountSummary] = []
    private let config = QuotaForecastConfig.default

    init(persists: Bool = true, directory: URL = UsageHistoryStore.defaultDirectory()) {
        self.persists = persists
        self.directory = directory
        self.archive = persists ? UsageHistoryStore.load(directory: directory) : .empty
        self.history = persists ? QuotaHistoryStore.load(directory) : [:]
        self.balanceSamples = persists ? BalanceHistoryStore.load(directory) : [:]
        // 持久化序列恢复后，把每个窗口最后一个样本时刻补进去，避免重启瞬间重复采样。
        for (key, samples) in history {
            if let last = samples.last { lastSampleAt[key] = last.at }
        }
        for (key, samples) in balanceSamples {
            if let last = samples.last { lastBalanceSampleAt[key] = last.at }
        }
    }

    /// 在余额刷新、项目用量刷新、跨天 tick 后调用。纯计算，不读系统时钟，now 由调用方注入。
    @discardableResult
    func record(readings: [BalanceReading], projectTotals: ProjectUsageTotals?, now: Date) -> UsageInsightsSnapshot {
        var usedNow: [String: Double] = [:]
        var freshKeys: Set<String> = []
        var appended = false
        var balanceAppended = false
        var sampled: [(reading: BalanceReading, readAt: Date)] = []

        for reading in readings {
            accountTitles[reading.id] = reading.title
            guard case .ok = reading.state, reading.isFresh(at: now), let updatedAt = reading.updatedAt else {
                continue
            }
            sampled.append((reading, updatedAt))
            for window in reading.windows {
                let key = QuotaForecastEngine.windowKey(provider: reading.id, window: window.id)
                windowTitles[key] = "\(reading.title) · \(window.title)"
                if let length = QuotaSemantics.windowLength(of: window) { windowLengths[key] = length }
                let used = Double(max(0, min(100, 100 - window.remainingPercent)))
                usedNow[key] = used
                freshKeys.insert(key)
                guard let resetAt = window.resetAt else { continue }
                if let previous = lastSampleAt[key], updatedAt <= previous { continue }
                let sample = QuotaForecastSample(at: updatedAt, usedPercent: used, resetAt: resetAt)
                QuotaForecastEngine.append(sample, to: &history, windowKey: key, config: config)
                lastSampleAt[key] = updatedAt
                appended = true
            }
            // 余额账户单独记序列：用于「按最近 7 天日均消耗估算还能用几天」。
            if QuotaSemantics.accountClass(for: reading) == .cashBalance,
               let amount = reading.numericValue, amount.isFinite,
               lastBalanceSampleAt[reading.id] != updatedAt {
                QuotaForecastEngine.appendBalance(QuotaBalanceSample(at: updatedAt, amount: amount),
                                                  to: &balanceSamples, accountKey: reading.id, config: config)
                lastBalanceSampleAt[reading.id] = updatedAt
                balanceAppended = true
            }
        }
        var forecasts: [String: QuotaExhaustionForecast] = [:]
        var pace: [String: QuotaPaceVerdict] = [:]
        for (key, samples) in history {
            let failed = !freshKeys.contains(key)
            forecasts[key] = QuotaForecastEngine.forecast(windowKey: key, history: history,
                                                         readFailed: failed, now: now, config: config)
            if let last = samples.last {
                // 窗口长度未知时 pace 明确返回 unknown，不再按固定 5 小时算周额度。
                pace[key] = QuotaForecastEngine.pace(usedPercent: last.usedPercent, resetAt: last.resetAt,
                                                     windowLength: windowLengths[key], now: now, config: config)
            }
        }
        // 账户额度语义 + 账户级预测：只在这份读数新鲜时产出。
        var metrics: [String: QuotaMetric] = [:]
        var summaries: [QuotaAccountSummary] = []
        for item in sampled {
            let reading = item.reading
            let metric = QuotaSemantics.metric(for: reading, now: now,
                                               balanceSamples: balanceSamples[reading.id] ?? [],
                                               forecasts: forecasts, config: config)
            metrics[reading.id] = metric
            let ownKeys = history.keys.filter { $0.hasPrefix(reading.id + ":") }
            let before = ownKeys.compactMap { forecasts[$0] }.first { $0.isBeforeReset }
            summaries.append(QuotaAccountSummary(provider: reading.id, metric: metric,
                                                  readAt: item.readAt, failed: false, connected: true,
                                                  forecast: before))
        }
        lastSummaries = summaries
        // headroom 只比较长窗口；短窗口越线只留「等本窗口重置」的提示。
        let triggered = QuotaForecastEngine.constraints(summaries: summaries, now: now, config: config)
        let headroom = QuotaForecastEngine.headroom(summaries: summaries, now: now, config: config)

        let events = QuotaForecastEngine.alerts(previous: previousUsed, current: usedNow, config: config)
        let alerts = events.filter { event in
            let last = lastAlertAt[event.windowKey + event.kind]
            guard last == nil || now.timeIntervalSince(last!) >= config.alertDedupe else { return false }
            lastAlertAt[event.windowKey + event.kind] = now
            return true
        }
        previousUsed = usedNow

        let updatedArchive = captureArchive(projectTotals: projectTotals, now: now)
        if let updatedArchive { archive = updatedArchive }

        if persists, appended || balanceAppended || updatedArchive != nil {
            let quotaSamples = appended ? history : nil
            let cashSamples = balanceAppended ? balanceSamples : nil
            // 只把值类型快照交给单一写入队列。界面与导出立即读取新内存状态。
            persistenceQueue.async { [directory] in
                if let quotaSamples { QuotaHistoryStore.save(quotaSamples, directory) }
                if let cashSamples { BalanceHistoryStore.save(cashSamples, directory) }
                if let updatedArchive { UsageHistoryStore.save(updatedArchive, directory: directory) }
            }
        }

        return UsageInsightsSnapshot(generatedAt: now, archive: archive, forecasts: forecasts,
                                    pace: pace, alerts: alerts, headroom: headroom,
                                    constraint: triggered.first, metrics: metrics,
                                    windowTitles: windowTitles, accountTitles: accountTitles)
    }

    /// 归档节流：项目用量每 30 秒刷新，但写盘最多每 5 分钟一次；跨天立即写一次新日。
    /// 价格口径未核对且本地日志没有模型归属，成本一律留空（显式未定价，不显示 $0.00）。
    private func captureArchive(projectTotals: ProjectUsageTotals?, now: Date) -> UsageHistoryArchive? {
        guard persists, let totals = projectTotals else { return nil }
        let last = lastArchiveCapture
        let crossedDay = last.map { UsageHistoryStore.dayKey($0) != UsageHistoryStore.dayKey(now) } ?? true
        guard crossedDay || last.map({ now.timeIntervalSince($0) >= 300 }) ?? true else { return nil }
        let observation = UsageHistoryObservation(source: "codex", model: "unknown",
                                                   inputTokens: totals.inputTokens,
                                                   outputTokens: totals.outputTokens,
                                                   cachedInputTokens: totals.cachedInputTokens,
                                                   turnCount: totals.turnCount,
                                                   costUSD: nil, samples: 1, updatedAt: now)
        lastArchiveCapture = now
        return UsageHistoryStore.updating(archive, observations: [observation], now: now)
    }

    /// 正常退出时等已排队的写入完成，保证重启后仍拿到最后入队的样本。
    func flushPendingWrites() { persistenceQueue.sync {} }

    func exportJSON() -> Data? { UsageHistoryExport.jsonData(archive) }
    func exportCSV() -> String { UsageHistoryExport.csvText(archive) }
}
