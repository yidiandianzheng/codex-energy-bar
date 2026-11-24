import Foundation

// 预测引擎移植自 quotabar/src/services/quota_forecast.ts（最小二乘 + 四道门槛）
// 与 headroom_hint.ts（跨账户调度），并补上 Claude-Code-Usage-Monitor 的 pace 第二意见。
// 两个上游都只在内存里保存读数序列且重启即失；这里把 Sample 做成 Codable，
// 由调用方决定是否持久化。引擎本身纯 Foundation、无 UI 依赖、now 全靠注入。

struct QuotaForecastSample: Codable, Equatable {
    let at: Date
    /// 0...100 的「已用百分比」。上游只报整数百分比，这是最小跨度门槛的由来。
    let usedPercent: Double
    let resetAt: Date

    var isValid: Bool {
        at.timeIntervalSinceReferenceDate.isFinite
            && usedPercent.isFinite
            && resetAt.timeIntervalSinceReferenceDate.isFinite
    }
}

enum QuotaForecastUnavailable: String, Codable, Equatable {
    case noSamples
    case tooFewSamples
    case spanTooShort
    case staleReading
    case readFailed
    case alreadyExhausted
    case resetPassed
    case nonPositiveSlope
    case nonFiniteResult
    case notConfigured
    case noComparableQuota

    var title: String {
        switch self {
        case .noSamples: return "样本不足"
        case .tooFewSamples: return "样本不足"
        case .spanTooShort: return "观测跨度不足"
        case .staleReading: return "读数已过期"
        case .readFailed: return "读取失败"
        case .alreadyExhausted: return "额度已耗尽"
        case .resetPassed: return "已进入重置"
        case .nonPositiveSlope: return "用量未持续上升"
        case .nonFiniteResult: return "预测结果无效"
        case .notConfigured: return "未配置"
        case .noComparableQuota: return "无可比较的百分比额度"
        }
    }
}

/// 「不预测」与「预测为 0」必须区分，禁止把 unknown 渲染成一个倒计时。
enum QuotaExhaustionForecast: Equatable {
    case unknown(QuotaForecastUnavailable)
    case beforeReset(exhaustAt: Date, resetAt: Date, burnRatePerMinute: Double)
    case afterReset(resetAt: Date, burnRatePerMinute: Double)

    var isBeforeReset: Bool {
        if case .beforeReset = self { return true }
        return false
    }
    var unavailableReason: QuotaForecastUnavailable? {
        if case .unknown(let reason) = self { return reason }
        return nil
    }
}

struct QuotaForecastConfig: Equatable {
    var lookback: TimeInterval = 3_600            // 拟合窗口 1 小时
    var minSamples: Int = 4                      // 最少 4 个样本
    var minSpan: TimeInterval = 900              // 首末跨度至少 15 分钟
    var maxSampleAge: TimeInterval = 600         // 读数超过 10 分钟不预测
    var resetShiftTolerance: TimeInterval = 900  // 重置时刻漂移容差
    var resetUsageDrop: Double = 1               // 用量下降 ≥1 点视为新周期
    var maxSamples: Int = 120
    var warningUsed: Double = 80                 // 剩余 20%
    var criticalUsed: Double = 95                // 剩余 5%
    var headroomMinRemaining: Double = 40
    var headroomMinAdvantage: Double = 30
    var paceTolerance: Double = 10               // ±10 个百分点
    /// 长窗口门槛：≥24 小时算「周 / 月额度」。只有长窗口低于阈值或预测重置前耗尽，
    /// 才允许建议换账户；5 小时这类短窗口耗尽只提示等本窗口重置。
    var longWindowMinimum: TimeInterval = 24 * 3_600
    var alertDedupe: TimeInterval = 12 * 3_600    // 同一告警 12 小时冷却
    /// 余额账户按最近 7 天日均消耗估算可用天数；跨度不足一天一律不预测。
    var balanceLookback: TimeInterval = 7 * 86_400
    var minBalanceSamples: Int = 2
    var minBalanceSpan: TimeInterval = 86_400
    var maxBalanceSampleAge: TimeInterval = 2 * 86_400
    var maxBalanceSamples: Int = 240

    static let `default` = QuotaForecastConfig()
}

struct QuotaPaceVerdict: Equatable {
    /// onTrack / slowDown / speedUp / unknown
    let label: String
    let elapsedPercent: Double
    let delta: Double
    /// 计算所用的窗口长度；nil 表示长度未知，此时 label 必为 unknown。
    var windowLength: TimeInterval? = nil

    var title: String {
        switch label {
        case "slowDown": return "用得偏快"
        case "speedUp": return "还有余量"
        case "onTrack": return "节奏正常"
        default: return "节奏未知"
        }
    }

    /// 文案里必须说清按多长的窗口算，避免把周额度读成 5 小时。
    var windowLengthText: String { Self.lengthText(windowLength) }

    static func lengthText(_ windowLength: TimeInterval?) -> String {
        guard let windowLength, windowLength.isFinite, windowLength > 0 else { return "窗口长度未知" }
        if windowLength >= 86_400 * 28 { return "约 30 天窗口" }
        if windowLength >= 86_400 {
            let days = (windowLength / 86_400).rounded()
            return "\(Int(days)) 天窗口"
        }
        let hours = (windowLength / 3_600).rounded()
        return "\(Int(hours)) 小时窗口"
    }
}

struct QuotaAlertEvent: Equatable {
    let windowKey: String
    /// 1 提醒 / 2 严重 / 3 耗尽
    let level: Int
    let kind: String
    let usedPercent: Double
}

/// 一个百分比窗口的当前状态。`windowLength` 未知时为 nil：
/// pace 与跨账户比较都按窗口真实长度走，绝不把周额度当 5 小时算。
struct QuotaWindowSample: Equatable {
    /// "账户 id:窗口 id"
    let key: String
    let title: String
    let usedPercent: Double
    let windowLength: TimeInterval?
    let resetAt: Date?
    let forecast: QuotaExhaustionForecast?

    var remainingPercent: Double { 100 - usedPercent }
}

/// 现金余额账户：没有可比较的百分比分母，只能按自身消耗估剩余天数。
struct QuotaBalanceEstimate: Equatable {
    let amount: Double
    let currency: String
    /// 最近 7 天日均消耗；nil 表示样本不足或没有净消耗，此时一律显示「无法估算」。
    let dailyBurn: Double?
    /// 按 dailyBurn 估算的可用天数；nil 同上，绝不换算成 100% 余量。
    let runwayDays: Double?
    let sampleCount: Int
    let unavailableReason: QuotaForecastUnavailable?
}

/// 积分账户：只展示余额与周期，不进入 headroom / 推荐池。
struct QuotaPointsEstimate: Equatable {
    let amount: Double?
    let valueText: String
    let cycleText: String?
}

/// 四类账户额度语义。只有 `.window` 可以跨账户横向比较。
enum QuotaMetric: Equatable {
    case windows([QuotaWindowSample])
    case balance(QuotaBalanceEstimate)
    case points(QuotaPointsEstimate)
    case unavailable(QuotaForecastUnavailable)

    var windows: [QuotaWindowSample] {
        if case .windows(let windows) = self { return windows }
        return []
    }

    /// 「没有额度窗口」不等于「已用 0%」：非窗口账户必须拿不到百分比。
    var mostConstrainedUsedPercent: Double? {
        let usable = windows.filter { $0.usedPercent.isFinite }
        return usable.map { $0.usedPercent }.max()
    }

    var isCrossAccountComparable: Bool {
        if case .windows = self { return true }
        return false
    }

    var balance: QuotaBalanceEstimate? {
        if case .balance(let estimate) = self { return estimate }
        return nil
    }

    var points: QuotaPointsEstimate? {
        if case .points(let points) = self { return points }
        return nil
    }

    var unavailableReason: QuotaForecastUnavailable? {
        if case .unavailable(let reason) = self { return reason }
        return nil
    }

    var title: String {
        switch self {
        case .windows: return "window"
        case .balance: return "balance"
        case .points: return "points"
        case .unavailable: return "unavailable"
        }
    }
}

/// 余额读数序列：与百分比窗口分开存，避免把 ¥ 金额当成 0% 已用。
struct QuotaBalanceSample: Codable, Equatable {
    let at: Date
    let amount: Double

    var isValid: Bool {
        at.timeIntervalSinceReferenceDate.isFinite && amount.isFinite
    }
}

struct QuotaAccountSummary: Equatable {
    let provider: String
    let metric: QuotaMetric
    let readAt: Date?
    let failed: Bool
    let connected: Bool
    /// 账户级预测：该账户最受限窗口的耗尽预测，供旧调用方兼容读取。
    let forecast: QuotaExhaustionForecast?

    /// 兼容旧口径：仅百分比窗口有值，余额 / 积分 / 失败账户为 nil。
    var mostConstrainedUsedPercent: Double? { metric.mostConstrainedUsedPercent }
}

enum QuotaConstraintReason: String, Equatable {
    /// 已用百分比越过阈值
    case threshold
    /// 预测会在本窗口重置前耗尽
    case runwayBeforeReset
}

/// 触发调度判断的那个窗口。`allowsCrossAccountSwitch` 只有长窗口才为真。
struct QuotaWindowConstraint: Equatable {
    let provider: String
    let windowKey: String
    let windowTitle: String
    let usedPercent: Double
    let remainingPercent: Double
    let resetAt: Date?
    let windowLength: TimeInterval?
    let reason: QuotaConstraintReason
    let allowsCrossAccountSwitch: Bool
}

struct QuotaHeadroomAdvice: Equatable {
    let constrainedProvider: String
    let alternativeProvider: String
    /// constrainedRemaining 必须来自触发切换的那个长窗口，不能混用其它窗口。
    let constrainedRemaining: Double
    let alternativeRemaining: Double
    let constrainedWindowKey: String
    let alternativeWindowKey: String
    let reason: QuotaConstraintReason
}

enum QuotaForecastEngine {
    static func windowKey(provider: String, window: String) -> String {
        "\(provider):\(window)"
    }

    /// 每个「账户 × 窗口」独立一条序列。周期切换在追加阶段处理，
    /// 不要用「过滤负值」事后补救，否则跨重置的断崖会污染拟合。
    static func append(_ sample: QuotaForecastSample,
                       to history: inout [String: [QuotaForecastSample]],
                       windowKey key: String,
                       config: QuotaForecastConfig = .default) {
        guard sample.isValid else { return }
        let previous = history[key] ?? []
        if let last = previous.last {
            if sample.at < last.at { return } // 乱序或设备时钟回拨：拒绝，不清空
            if startsNewPeriod(last: last, next: sample, config: config) {
                history[key] = [sample]
                return
            }
        }
        let kept = previous.filter { $0.at < sample.at && sample.at.timeIntervalSince($0.at) <= config.lookback }
        history[key] = Array((kept + [sample]).suffix(config.maxSamples))
    }

    static func startsNewPeriod(last: QuotaForecastSample, next: QuotaForecastSample,
                                config: QuotaForecastConfig = .default) -> Bool {
        abs(next.resetAt.timeIntervalSince(last.resetAt)) > config.resetShiftTolerance
            || next.usedPercent <= last.usedPercent - config.resetUsageDrop
            || next.at >= last.resetAt
    }

    /// 一元最小二乘，单位统一为「百分点 / 分钟」。
    static func burnRatePerMinute(_ samples: [QuotaForecastSample]) -> Double {
        guard let origin = samples.first?.at, samples.count >= 2 else { return 0 }
        let xs = samples.map { $0.at.timeIntervalSince(origin) }
        let ys = samples.map(\.usedPercent)
        let n = Double(xs.count)
        let meanX = xs.reduce(0, +) / n
        let meanY = ys.reduce(0, +) / n
        var numerator = 0.0
        var denominator = 0.0
        for (x, y) in zip(xs, ys) {
            numerator += (x - meanX) * (y - meanY)
            denominator += (x - meanX) * (x - meanX)
        }
        guard denominator > 0 else { return 0 }
        let ratePerSecond = numerator / denominator
        return ratePerSecond.isFinite ? ratePerSecond * 60 : 0
    }

    static func forecast(windowKey key: String,
                         history: [String: [QuotaForecastSample]],
                         readFailed: Bool = false,
                         now: Date,
                         config: QuotaForecastConfig = .default) -> QuotaExhaustionForecast {
        if readFailed { return .unknown(.readFailed) }
        guard let samples = history[key], let last = samples.last else { return .unknown(.noSamples) }
        if now.timeIntervalSince(last.at) > config.maxSampleAge { return .unknown(.staleReading) }
        if last.usedPercent >= 100 { return .unknown(.alreadyExhausted) }
        if last.resetAt <= now { return .unknown(.resetPassed) }
        let recent = samples.filter { last.at.timeIntervalSince($0.at) <= config.lookback }
        if recent.count < config.minSamples { return .unknown(.tooFewSamples) }
        if let first = recent.first, last.at.timeIntervalSince(first.at) < config.minSpan {
            return .unknown(.spanTooShort)
        }
        let rate = burnRatePerMinute(recent)
        guard rate.isFinite, rate > 0 else { return .unknown(.nonPositiveSlope) }
        let minutes = (100 - last.usedPercent) / rate
        guard minutes.isFinite, minutes >= 0 else { return .unknown(.nonFiniteResult) }
        let exhaustAt = last.at.addingTimeInterval(minutes * 60)
        guard exhaustAt.timeIntervalSinceReferenceDate.isFinite else { return .unknown(.nonFiniteResult) }
        if exhaustAt < last.resetAt {
            return .beforeReset(exhaustAt: exhaustAt, resetAt: last.resetAt, burnRatePerMinute: rate)
        }
        return .afterReset(resetAt: last.resetAt, burnRatePerMinute: rate)
    }

    /// 样本不足时的第二意见：已用% 与「窗口已过时间%」比较，±10 点内算正常。
    /// 窗口长度由调用方按真实窗口传入：5 小时就按 5 小时，周额度按 7 天，月额度按 30 天。
    /// 长度未知时明确返回 unknown，绝不退回固定的 5 小时假设。
    static func pace(usedPercent: Double, resetAt: Date, windowLength: TimeInterval?, now: Date,
                    config: QuotaForecastConfig = .default) -> QuotaPaceVerdict {
        guard usedPercent.isFinite, usedPercent > 0, usedPercent < 100,
              let length = windowLength, length.isFinite, length > 0,
              resetAt.timeIntervalSinceReferenceDate.isFinite else {
            return QuotaPaceVerdict(label: "unknown", elapsedPercent: 0, delta: 0, windowLength: windowLength)
        }
        let start = resetAt.addingTimeInterval(-length)
        let ratio = min(1, max(0, now.timeIntervalSince(start) / length))
        let elapsedPercent = ratio * 100
        let delta = usedPercent - elapsedPercent
        let label = delta > config.paceTolerance ? "slowDown"
            : delta < -config.paceTolerance ? "speedUp" : "onTrack"
        return QuotaPaceVerdict(label: label, elapsedPercent: elapsedPercent, delta: delta,
                               windowLength: length)
    }

    /// 窗口是否算「周 / 月额度」这类长窗口。长度未知时按短窗口处理：
    /// 不确定就不允许建议换账户，宁可只提示等重置。
    static func isLongWindow(_ window: QuotaWindowSample,
                             config: QuotaForecastConfig = .default) -> Bool {
        guard let length = window.windowLength, length.isFinite, length > 0 else { return false }
        return length >= config.longWindowMinimum
    }

    /// 读数新鲜且可用的账户才能进调度池：失败、掉线、过期读数一律排除。
    static func isSchedulable(_ summary: QuotaAccountSummary, now: Date,
                              config: QuotaForecastConfig = .default) -> Bool {
        guard summary.connected, !summary.failed, let readAt = summary.readAt else { return false }
        guard summary.metric.isCrossAccountComparable else { return false }
        let age = now.timeIntervalSince(readAt)
        return age >= 0 && age <= config.maxSampleAge
    }

    /// 越过阈值或预测重置前耗尽的窗口，按最受限排序。
    /// 短窗口（5 小时这类）只提示等本窗口重置；长窗口才允许建议换账户。
    static func constraints(summaries: [QuotaAccountSummary], now: Date,
                            config: QuotaForecastConfig = .default) -> [QuotaWindowConstraint] {
        var found: [QuotaWindowConstraint] = []
        for summary in summaries where isSchedulable(summary, now: now, config: config) {
            for window in summary.metric.windows where window.usedPercent.isFinite {
                let long = isLongWindow(window, config: config)
                let runsOutFirst = window.forecast?.isBeforeReset ?? false
                guard window.usedPercent >= config.warningUsed || runsOutFirst else { continue }
                found.append(QuotaWindowConstraint(
                    provider: summary.provider,
                    windowKey: window.key,
                    windowTitle: window.title,
                    usedPercent: window.usedPercent,
                    remainingPercent: window.remainingPercent,
                    resetAt: window.resetAt,
                    windowLength: window.windowLength,
                    reason: window.usedPercent >= config.warningUsed ? .threshold : .runwayBeforeReset,
                    allowsCrossAccountSwitch: long
                ))
            }
        }
        return found.sorted { lhs, rhs in
            if lhs.usedPercent != rhs.usedPercent { return lhs.usedPercent > rhs.usedPercent }
            if lhs.allowsCrossAccountSwitch != rhs.allowsCrossAccountSwitch {
                return lhs.allowsCrossAccountSwitch
            }
            return lhs.windowKey < rhs.windowKey
        }
    }

    /// 触发：某个周 / 月长窗口已用 ≥80% 或预测在重置前耗尽。
    /// 备选：另一个百分比账户的同类长窗口，剩余 ≥40% 且比触发窗口多 ≥30 个百分点，
    /// 且自身不会在重置前耗尽。余额、积分、失败 / 过期读数绝不参与比较。
    /// 只有 5 小时窗口耗尽时返回 nil：那只该等窗口重置，不该换账户。
    static func headroom(summaries: [QuotaAccountSummary], now: Date,
                         config: QuotaForecastConfig = .default) -> QuotaHeadroomAdvice? {
        let triggered = constraints(summaries: summaries, now: now, config: config)
        guard let constrained = triggered.first(where: \.allowsCrossAccountSwitch) else { return nil }
        let alternatives: [(summary: QuotaAccountSummary, window: QuotaWindowSample)] =
            summaries.compactMap { summary in
            guard summary.provider != constrained.provider,
                  isSchedulable(summary, now: now, config: config) else { return nil }
            // 备选也按长窗口比较：5 小时窗口的「剩 100%」顶替不了周额度。
            let longWindows = summary.metric.windows.filter { window in
                window.usedPercent.isFinite && isLongWindow(window, config: config)
            }
            guard let best = longWindows.min(by: { $0.usedPercent < $1.usedPercent }),
                  best.forecast?.isBeforeReset != true,
                  best.remainingPercent >= config.headroomMinRemaining,
                  best.remainingPercent - constrained.remainingPercent >= config.headroomMinAdvantage
            else { return nil }
            return (summary, best)
        }
        guard let winner = alternatives.min(by: { $0.window.usedPercent < $1.window.usedPercent }) else {
            return nil
        }
        return QuotaHeadroomAdvice(constrainedProvider: constrained.provider,
                                   alternativeProvider: winner.summary.provider,
                                   constrainedRemaining: constrained.remainingPercent,
                                   alternativeRemaining: winner.window.remainingPercent,
                                   constrainedWindowKey: constrained.windowKey,
                                   alternativeWindowKey: winner.window.key,
                                   reason: constrained.reason)
    }

    /// 余额账户按同一序列追加采样：乱序与过期时间戳直接拒绝，不按「过滤负值」补救。
    static func appendBalance(_ sample: QuotaBalanceSample,
                              to history: inout [String: [QuotaBalanceSample]],
                              accountKey key: String,
                              config: QuotaForecastConfig = .default) {
        guard sample.isValid else { return }
        var previous = history[key] ?? []
        if let last = previous.last {
            if sample.at < last.at { return }
            // 同一时刻重复采样：覆盖那一条，而不是追加成两条。
            if sample.at == last.at { previous[previous.count - 1] = sample } else { previous.append(sample) }
        } else {
            previous.append(sample)
        }
        let cutoff = sample.at.addingTimeInterval(-config.balanceLookback - config.maxBalanceSampleAge)
        previous = previous.filter { $0.at >= cutoff && $0.at <= sample.at }
        history[key] = Array(previous.suffix(config.maxBalanceSamples))
    }

    /// 余额可用天数：只在最近 7 天里确有净消耗时估算，样本不足返回原因而不是 0 天。
    static func balanceRunway(samples: [QuotaBalanceSample], amount: Double, currency: String,
                              now: Date,
                              config: QuotaForecastConfig = .default) -> QuotaBalanceEstimate {
        let unusable: (QuotaForecastUnavailable) -> QuotaBalanceEstimate = { reason in
            QuotaBalanceEstimate(amount: amount, currency: currency, dailyBurn: nil, runwayDays: nil,
                                 sampleCount: samples.count, unavailableReason: reason)
        }
        guard amount.isFinite else { return unusable(.nonFiniteResult) }
        if amount <= 0 { return unusable(.alreadyExhausted) }
        let recent = samples.filter { $0.isValid && now.timeIntervalSince($0.at) <= config.balanceLookback }
        if recent.count < config.minBalanceSamples { return unusable(.tooFewSamples) }
        guard let first = recent.first, let last = recent.last else { return unusable(.noSamples) }
        if now.timeIntervalSince(last.at) > config.maxBalanceSampleAge { return unusable(.staleReading) }
        let span = last.at.timeIntervalSince(first.at)
        if span < config.minBalanceSpan { return unusable(.spanTooShort) }
        let decline = first.amount - last.amount
        guard decline > 0 else { return unusable(.nonPositiveSlope) }
        let dailyBurn = decline / max(1, (span / 86_400).rounded(.up))
        guard dailyBurn.isFinite, dailyBurn > 0 else { return unusable(.nonPositiveSlope) }
        let runwayDays = amount / dailyBurn
        guard runwayDays.isFinite, runwayDays >= 0 else { return unusable(.nonFiniteResult) }
        return QuotaBalanceEstimate(amount: amount, currency: currency, dailyBurn: dailyBurn,
                                    runwayDays: runwayDays, sampleCount: recent.count,
                                    unavailableReason: nil)
    }

    /// 阈值告警是「向上穿越」而不是状态判定。冷却状态由调用方持有，引擎只产出事件。
    static func alerts(previous: [String: Double]?, current: [String: Double],
                       config: QuotaForecastConfig = .default) -> [QuotaAlertEvent] {
        var events: [QuotaAlertEvent] = []
        let tiers: [(Double, Int, String)] = [
            (config.warningUsed, 1, "threshold80"),
            (config.criticalUsed, 2, "threshold95"),
            (100, 3, "threshold100"),
        ]
        for (key, used) in current where used.isFinite {
            let before = previous?[key]
            let crossed = tiers.filter { threshold, _, _ in
                used >= threshold && (before.map { $0 < threshold } ?? true)
            }
            guard let highest = crossed.sorted(by: { $0.0 > $1.0 }).first else { continue }
            events.append(QuotaAlertEvent(windowKey: key, level: highest.1,
                                          kind: highest.2, usedPercent: used))
        }
        return events.sorted { $0.windowKey < $1.windowKey }
    }
}
