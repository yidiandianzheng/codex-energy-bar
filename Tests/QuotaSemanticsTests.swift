import Foundation

// 额度语义回归：现金余额 / 积分 / 百分比窗口 / 不可用四类必须分开，
// 「没有额度窗口」绝不能读成「已用 0%」，只有百分比窗口参与横向比较。
// 这一层全是纯函数：分类、窗口长度、节奏判定、余额估算、可比较池筛选。

private let base = date("2026-11-14T12:00:00Z")!
private let weekly: TimeInterval = 7 * 86_400
private let fiveHour: TimeInterval = 5 * 3_600
private let config = QuotaForecastConfig.default

private func date(_ raw: String) -> Date? {
    let formatter = ISO8601DateFormatter()
    formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    if let exact = formatter.date(from: raw) { return exact }
    let plain = ISO8601DateFormatter()
    plain.formatOptions = [.withInternetDateTime]
    return plain.date(from: raw)
}

private func day(_ offset: TimeInterval) -> Date { base.addingTimeInterval(offset) }

private func reading(id: String, title: String = "账户", state: BalanceState = .ok,
                     numericValue: Double? = nil, currency: String? = nil,
                     percent: Int? = nil, usedText: String? = nil,
                     windows: [BalanceWindowReading] = [], updatedAt: Date? = nil,
                     billingCycleEnd: Date? = nil) -> BalanceReading {
    BalanceReading(id: id, title: title, systemImage: "circle", valueText: nil,
                   unitPrefix: nil, unitSuffix: nil, caption: nil, detail: nil, percent: percent,
                   usedText: usedText, windows: windows, state: state, sourceURL: nil,
                   updatedAt: updatedAt ?? day(-120),
                   numericValue: numericValue, currency: currency, billingCycleEnd: billingCycleEnd)
}

private func window(_ id: String, _ title: String, remaining: Int, resetOffset: TimeInterval,
                    durationMins: Int? = nil) -> BalanceWindowReading {
    BalanceWindowReading(id: id, title: title, remainingPercent: remaining,
                         resetAt: day(resetOffset), durationMins: durationMins)
}

private func sum(_ metric: QuotaMetric) -> Double {
    metric.windows.reduce(0) { partial, item in partial + item.usedPercent }
}

private func check(_ condition: Bool, _ message: String, into failures: inout [String]) {
    if !condition { failures.append(message) }
}

private func checkClose(_ lhs: Double, _ rhs: Double, tolerance: Double = 0.001,
                        message: String, into failures: inout [String]) {
    check(abs(lhs - rhs) <= tolerance, message, into: &failures)
}

private func runway(days: [QuotaBalanceSample], amount: Double, currency: String = "CNY",
                    now: Date = base) -> QuotaBalanceEstimate {
    QuotaForecastEngine.balanceRunway(samples: days, amount: amount, currency: currency, now: now, config: config)
}

private func checkEstimate(_ estimate: QuotaBalanceEstimate, _ label: String,
                           dailyBurn: Double?, runwayDays: Double?, sampleCount: Int? = nil,
                           reason: QuotaForecastUnavailable? = nil, into failures: inout [String]) {
    switch (dailyBurn, runwayDays) {
    case let (burn?, days?):
        checkClose(estimate.dailyBurn ?? -1, burn, message: "\(label): unexpected daily burn", into: &failures)
        checkClose(estimate.runwayDays ?? -1, days, message: "\(label): unexpected runway days", into: &failures)
    case (nil, nil):
        check(estimate.dailyBurn == nil, "\(label): daily burn must stay unknown", into: &failures)
        check(estimate.runwayDays == nil, "\(label): runway days must stay unknown", into: &failures)
    default:
        failures.append("\(label): the estimate expectation itself is inconsistent")
    }
    if let sampleCount {
        check(estimate.sampleCount == sampleCount, "\(label): unexpected sample count", into: &failures)
    }
    check(estimate.unavailableReason == reason,
          "\(label): expected reason \(String(describing: reason))", into: &failures)
}

// MARK: - 账户分类

private func checkAccountClass(into failures: inout [String]) {
    check(QuotaSemantics.accountClass(for: reading(id: "deepseek", numericValue: 18.37, currency: "CNY"))
            == .cashBalance, "deepseek must classify as a cash balance", into: &failures)
    check(QuotaSemantics.accountClass(for: reading(id: "qoder", numericValue: 1_661, currency: "credits"))
            == .credits, "qoder credits must classify as points, not a percent window", into: &failures)
    check(QuotaSemantics.accountClass(for: reading(id: "trae", numericValue: 1_750.7, currency: "credits"))
            == .credits, "trae credits must classify as points", into: &failures)
    check(QuotaSemantics.accountClass(for: reading(id: "codex",
                                                   windows: [window("5h", "当前时段", remaining: 88, resetOffset: 3_600)]))
            == .percentWindow, "codex with real windows must classify as a percent window", into: &failures)
    check(QuotaSemantics.accountClass(for: reading(id: "deepseek")) == .unavailable,
          "a balance account without an amount is unavailable, never zero percent used", into: &failures)
    check(QuotaSemantics.accountClass(for: reading(id: "unknown-account")) == .unavailable,
          "an unregistered account without windows must not default to zero percent used", into: &failures)
    check(QuotaSemantics.accountClass(for: reading(id: "newcomer",
                                                   windows: [window("p", "额度", remaining: 40, resetOffset: 86_400)]))
            == .percentWindow, "an unregistered account with real windows is comparable", into: &failures)
    check(QuotaSemantics.accountClass(for: reading(id: "deepseek", state: .failed("读取失败"),
                                                   numericValue: 18.37, currency: "CNY")) == .unavailable,
          "a failed read is unavailable even for a known balance account", into: &failures)
    check(QuotaSemantics.accountClass(for: reading(id: "qoder", state: .unconfigured("未配置"))) == .unavailable,
          "an unconfigured credits account is unavailable", into: &failures)
    check(QuotaSemantics.accountClass(for: reading(id: "deepseek", numericValue: -2, currency: "CNY")) == .unavailable,
          "a negative balance reading is not a usable quota", into: &failures)
    check(QuotaSemantics.accountClass(for: reading(id: "deepseek", numericValue: .nan, currency: "CNY")) == .unavailable,
          "a non-finite balance reading is not a usable quota", into: &failures)
    check(QuotaSemantics.accountClass(for: reading(id: "deepseek", numericValue: 0, currency: "CNY")) == .cashBalance,
          "a spent-to-zero balance is still a real balance, not an unconfigured account", into: &failures)

    let mixed = reading(id: "doubao", windows: [
        window("FREE", "个人免费", remaining: 20, resetOffset: 86_400),
        window("INC-1", "活动赠送", remaining: 0, resetOffset: 86_400),
        window("ENT-1", "企业池", remaining: 0, resetOffset: 86_400),
    ])
    check(QuotaSemantics.schedulableWindows(of: mixed).map(\.id) == ["FREE"],
          "gift and enterprise pools stay out of the scheduling window set", into: &failures)
}

// MARK: - 窗口长度

private func checkWindowLength(into failures: inout [String]) {
    checkClose(QuotaSemantics.windowLength(of: window("w", "当前时段", remaining: 5, resetOffset: 0,
                                                      durationMins: 300)) ?? -1, fiveHour,
               message: "durationMins must win over the title", into: &failures)
    checkClose(QuotaSemantics.windowLength(of: window("w", "近 7 天", remaining: 5, resetOffset: 0)) ?? -1,
               weekly, message: "a seven day title must read as a weekly window", into: &failures)
    checkClose(QuotaSemantics.windowLength(of: window("w", "每周额度", remaining: 5, resetOffset: 0)) ?? -1,
               weekly, message: "a 周 title without digits defaults to seven days", into: &failures)
    checkClose(QuotaSemantics.windowLength(of: window("w", "每月额度", remaining: 5, resetOffset: 0)) ?? -1,
               30 * 86_400, message: "a 月 title must read as a thirty day window", into: &failures)
    check(QuotaSemantics.windowLength(of: window("w", "当前时段", remaining: 5, resetOffset: 0)) == nil,
          "a slot title without a length must stay unknown", into: &failures)
    checkClose(QuotaSemantics.windowLength(of: window("w", "5 小时额度", remaining: 5, resetOffset: 0)) ?? -1,
               fiveHour, message: "a five hour title must read as a short window", into: &failures)
    check(QuotaSemantics.windowLength(of: window("w", "小时额度", remaining: 5, resetOffset: 0)) == nil,
          "an hour title without a number must stay unknown instead of guessing", into: &failures)
    check(QuotaSemantics.windowLength(of: window("w", "自定义池", remaining: 5, resetOffset: 0)) == nil,
          "an unrecognised window length must stay unknown", into: &failures)
    check(QuotaSemantics.windowLength(of: window("w", "自定义池", remaining: 5, resetOffset: 0,
                                                 durationMins: 0)) == nil,
          "zero minutes is not a window length", into: &failures)
    check(QuotaSemantics.windowLength(of: window("w", "近 99 天", remaining: 5, resetOffset: 0)) == nil,
          "an out-of-range day count must stay unknown", into: &failures)
}

// MARK: - 额度语义换算

private func checkMetricClassification(into failures: inout [String]) {
    let windows = reading(id: "codex", windows: [
        window("5h", "当前时段", remaining: 20, resetOffset: 3_600, durationMins: 300),
        window("weekly", "近 7 天", remaining: 5, resetOffset: 2 * 86_400, durationMins: 10_080),
    ])
    let metrics = QuotaSemantics.metric(for: windows, now: base, balanceSamples: [], forecasts: [:])
    check(metrics.windows.count == 2, "both windows must survive into the metric", into: &failures)
    checkClose(sum(metrics), 175, message: "window usage must come from the remaining percents", into: &failures)
    check(metrics.windows.first(where: { $0.key == "codex:weekly" })?.windowLength == weekly,
          "the weekly window must carry a seven day length, not five hours", into: &failures)
    check(metrics.windows.first(where: { $0.key == "codex:5h" })?.windowLength == fiveHour,
          "the short window must keep its own length", into: &failures)
    check(metrics.isCrossAccountComparable, "a percent-window account is comparable", into: &failures)

    let cash = QuotaSemantics.metric(for: reading(id: "deepseek", numericValue: 18.37, currency: "CNY"),
                                     now: base, balanceSamples: [], forecasts: [:])
    check(cash.mostConstrainedUsedPercent == nil, "a cash balance must never expose a used percent", into: &failures)
    check(!cash.isCrossAccountComparable, "a cash balance is not cross-account comparable", into: &failures)
    check(cash.balance?.sampleCount == 0, "an empty balance history must report zero samples", into: &failures)
    check(cash.balance?.dailyBurn == nil, "no history means no daily burn", into: &failures)

    let points = QuotaSemantics.metric(for: reading(id: "qoder", numericValue: 1_661, currency: "credits",
                                                    billingCycleEnd: day(9 * 86_400)),
                                       now: base, balanceSamples: [], forecasts: [:])
    check(points.mostConstrainedUsedPercent == nil, "credits must never expose a used percent", into: &failures)
    check(!points.isCrossAccountComparable, "credits are not cross-account comparable", into: &failures)
    check(points.points?.amount == 1_661, "credits must carry the raw amount", into: &failures)
    check(points.points?.cycleText?.hasPrefix("至 ") == true, "credits must show the cycle end", into: &failures)

    let missingAmount = QuotaSemantics.metric(for: reading(id: "deepseek", updatedAt: day(-1_000)),
                                              now: base, balanceSamples: [], forecasts: [:])
    check(missingAmount.unavailableReason == .staleReading,
          "an out-of-date balance read must say the reading is stale", into: &failures)
    check(missingAmount.mostConstrainedUsedPercent == nil,
          "an unavailable account must not expose zero used", into: &failures)
    let neverRead = QuotaSemantics.metric(for: reading(id: "deepseek", state: .loading),
                                          now: base, balanceSamples: [], forecasts: [:])
    check(neverRead.unavailableReason == .noSamples, "a loading account says 样本不足", into: &failures)

    let unconfigured = QuotaSemantics.metric(for: reading(id: "zcode", state: .unconfigured("未配置")),
                                             now: base, balanceSamples: [], forecasts: [:])
    check(unconfigured.unavailableReason == .notConfigured, "an unconfigured account says 未配置", into: &failures)

    // 过期读数由 evaluated(at:) 降级成 stale，之后分类为不可用；直接丢一份「旧的 ok 读数」给
    // metric 是不成立的用法，这里按真实调用链验证。
    let staleWindows = reading(id: "codex", windows: [window("w", "近 7 天", remaining: 50, resetOffset: 86_400)],
                               updatedAt: day(-400)).evaluated(at: base)
    let stale = QuotaSemantics.metric(for: staleWindows, now: base, balanceSamples: [], forecasts: [:])
    check(stale.unavailableReason == .staleReading, "an out-of-date window read must say stale", into: &failures)
    check(stale.mostConstrainedUsedPercent == nil, "a stale read must not feed the scheduler", into: &failures)

    let outsideRange = reading(id: "codex", windows: [window("w", "近 7 天", remaining: 140, resetOffset: 86_400)])
    check(QuotaSemantics.metric(for: outsideRange, now: base, balanceSamples: [], forecasts: [:])
            .unavailableReason == .noComparableQuota,
          "a percent outside zero…hundred is dropped, not clamped into a fake quota", into: &failures)
}

// MARK: - 余额可用天数

private func checkBalanceEstimate(into failures: inout [String]) {
    // 每天掉 6 元：七天跨度 42 元 → 日均 6 → 18 元还能撑 3 天。序列按时间正序给，和最旧→最新一致。
    let declining = (0...7).map { QuotaBalanceSample(at: day(-86_400 * Double(7 - $0)), amount: 60.0 - 6.0 * Double($0)) }
    checkEstimate(runway(days: declining, amount: 18), "steady decline",
                  dailyBurn: 6, runwayDays: 3, sampleCount: 8, into: &failures)
    checkEstimate(runway(days: declining, amount: 30), "half the balance left",
                  dailyBurn: 6, runwayDays: 5, into: &failures)

    let tooFew = [QuotaBalanceSample(at: day(-30 * 86_400), amount: 100),
                  QuotaBalanceSample(at: day(-1 * 86_400), amount: 90)]
    checkEstimate(runway(days: tooFew, amount: 20), "one sample inside the week",
                  dailyBurn: nil, runwayDays: nil, sampleCount: 2, reason: .tooFewSamples, into: &failures)

    let sameDay = [QuotaBalanceSample(at: day(-2 * 3_600), amount: 100),
                   QuotaBalanceSample(at: day(-1 * 3_600), amount: 90)]
    checkEstimate(runway(days: sameDay, amount: 20), "span under one day",
                  dailyBurn: nil, runwayDays: nil, reason: .spanTooShort, into: &failures)

    let rising = [QuotaBalanceSample(at: day(-3 * 86_400), amount: 20),
                  QuotaBalanceSample(at: day(-2 * 86_400), amount: 40),
                  QuotaBalanceSample(at: day(-1 * 86_400), amount: 60)]
    checkEstimate(runway(days: rising, amount: 60), "balance top-up",
                  dailyBurn: nil, runwayDays: nil, reason: .nonPositiveSlope, into: &failures)

    let flat = [QuotaBalanceSample(at: day(-3 * 86_400), amount: 50),
                QuotaBalanceSample(at: day(-2 * 86_400), amount: 50),
                QuotaBalanceSample(at: day(-1 * 86_400), amount: 50)]
    checkEstimate(runway(days: flat, amount: 50), "no net burn",
                  dailyBurn: nil, runwayDays: nil, reason: .nonPositiveSlope, into: &failures)

    let old = [QuotaBalanceSample(at: day(-20 * 86_400), amount: 100),
               QuotaBalanceSample(at: day(-10 * 86_400), amount: 40)]
    checkEstimate(runway(days: old, amount: 20), "history older than a week",
                  dailyBurn: nil, runwayDays: nil, sampleCount: 2, reason: .tooFewSamples, into: &failures)

    let recentButStale = [QuotaBalanceSample(at: day(-4 * 86_400), amount: 100),
                          QuotaBalanceSample(at: day(-3 * 86_400), amount: 40)]
    checkEstimate(runway(days: recentButStale, amount: 20), "last sample two days ago",
                  dailyBurn: nil, runwayDays: nil, reason: .staleReading, into: &failures)

    checkEstimate(runway(days: declining, amount: 0), "already drained",
                  dailyBurn: nil, runwayDays: nil, reason: .alreadyExhausted, into: &failures)
    checkEstimate(runway(days: declining, amount: .nan), "unreadable amount",
                  dailyBurn: nil, runwayDays: nil, reason: .nonFiniteResult, into: &failures)

    // 跨度两天：日均按向上取整的天数摊平，不夸大消耗速度。
    let twoDays = [QuotaBalanceSample(at: day(-3 * 86_400), amount: 100),
                   QuotaBalanceSample(at: day(-1 * 86_400), amount: 90)]
    checkEstimate(runway(days: twoDays, amount: 20), "two day span",
                  dailyBurn: 5, runwayDays: 4, into: &failures)

    if case .balance(let estimate) = QuotaSemantics.metric(for: reading(id: "deepseek", numericValue: 20,
                                                                        currency: "CNY"),
                                                            now: base, balanceSamples: twoDays, forecasts: [:]) {
        check(QuotaSemantics.balanceText(estimate) == "余额 ¥20.00 · 日均消耗 5.00，约 4.0 天",
              "balance wording must carry the amount and the estimate", into: &failures)
    } else {
        failures.append("a live balance reading must produce a balance metric")
    }
    let unusable = runway(days: [], amount: 20)
    check(QuotaSemantics.balanceText(unusable).contains("无法估算"),
          "an unevaluable balance must say so instead of a percentage", into: &failures)
    check(!QuotaSemantics.balanceText(unusable).contains("%"),
          "the balance wording must never invent a percent", into: &failures)
    // 有原样文案时用读数给定的金额（币种符号由 balanceText 统一加），不重新格式化裸数字。
    check(QuotaSemantics.balanceText(unusable, formatted: "18.37").hasPrefix("余额 ¥18.37"),
          "the formatted amount must come from the reading, not the raw number", into: &failures)
}

private func checkBalanceSampling(into failures: inout [String]) {
    var history: [String: [QuotaBalanceSample]] = [:]
    let earliest = day(-3 * 86_400)
    QuotaForecastEngine.appendBalance(QuotaBalanceSample(at: earliest, amount: 100), to: &history, accountKey: "deepseek")
    QuotaForecastEngine.appendBalance(QuotaBalanceSample(at: day(-2 * 86_400), amount: 90), to: &history, accountKey: "deepseek")
    // 时间戳回拨的样本必须被拒绝，而不是插进序列中间。
    QuotaForecastEngine.appendBalance(QuotaBalanceSample(at: earliest.addingTimeInterval(-60), amount: 95),
                                      to: &history, accountKey: "deepseek")
    check(history["deepseek"]?.count == 2, "an out-of-order balance sample must be rejected", into: &failures)
    check(history["deepseek"]?.last?.at == day(-2 * 86_400), "the balance series must stay sorted", into: &failures)
    // 同一时刻重复采样：覆盖而不是追加。
    QuotaForecastEngine.appendBalance(QuotaBalanceSample(at: day(-2 * 86_400), amount: 88), to: &history, accountKey: "deepseek")
    check(history["deepseek"]?.count == 2, "a re-stamp of the same instant replaces the sample", into: &failures)
    check(history["deepseek"]?.last?.amount == 88, "the newest value for that instant must win", into: &failures)
    // 非有限值不进序列。
    QuotaForecastEngine.appendBalance(QuotaBalanceSample(at: day(-86_400), amount: .nan), to: &history, accountKey: "deepseek")
    check(history["deepseek"]?.count == 2, "a non-finite balance must never enter the series", into: &failures)
    // 余额序列与百分比窗口序列互不混用。
    check(history["deepseek"]?.allSatisfy { $0.isValid } == true, "every stored balance sample must be valid", into: &failures)
}

// MARK: - 节奏判定

private func checkPace(into failures: inout [String]) {
    let reset = base.addingTimeInterval(2 * 86_400)
    // 同一份读数、同一个重置时刻：按 7 天窗口算与按 2 天窗口算结论相反，
    // 把周额度当成 5 小时算会得出完全错误的节奏。
    let week = QuotaForecastEngine.pace(usedPercent: 60, resetAt: reset, windowLength: weekly, now: base)
    check(week.label == "speedUp", "a weekly window paced over seven days is ahead of schedule", into: &failures)
    checkClose(week.elapsedPercent, 500.0 / 7.0, tolerance: 0.01,
               message: "the weekly elapsed share must be read off the week", into: &failures)
    let shortPeriod = QuotaForecastEngine.pace(usedPercent: 60, resetAt: reset, windowLength: 2 * 86_400, now: base)
    check(shortPeriod.label == "slowDown", "the same read paced over a two day window is behind schedule", into: &failures)

    // 窗口起点 = 重置时刻 - 窗口长度：剩 1 小时的 5 小时窗口正好走了 80%，用量 80% 即「按节奏」。
    let onTrack = QuotaForecastEngine.pace(usedPercent: 80, resetAt: base.addingTimeInterval(3_600),
                                           windowLength: fiveHour, now: base)
    check(onTrack.label == "onTrack", "a five hour window at 80 percent elapsed is on track", into: &failures)
    check(onTrack.windowLengthText == "5 小时窗口", "the verdict must name the window it used", into: &failures)
    check(week.windowLengthText == "7 天窗口", "the weekly verdict must say seven days", into: &failures)

    let unknown = QuotaForecastEngine.pace(usedPercent: 45, resetAt: reset, windowLength: nil, now: base)
    check(unknown.label == "unknown", "an unknown window length must not pretend to be five hours", into: &failures)
    check(unknown.windowLengthText == "窗口长度未知", "the verdict must say the length is unknown", into: &failures)
    check(unknown.delta == 0, "an unknown verdict must not quote a made-up delta", into: &failures)
    let fresh = QuotaForecastEngine.pace(usedPercent: 0, resetAt: reset, windowLength: weekly, now: base)
    check(fresh.label == "unknown", "a window that has not been used yet is not a pace verdict", into: &failures)
    let month = QuotaForecastEngine.pace(usedPercent: 10, resetAt: base.addingTimeInterval(20 * 86_400),
                                         windowLength: 30 * 86_400, now: base)
    check(month.windowLengthText == "约 30 天窗口", "a monthly window must read as about thirty days", into: &failures)
}

// MARK: - 可比较池与横向建议

private func summary(id: String, usedPercent: Double, length: TimeInterval?, resetOffset: TimeInterval,
                     forecast: QuotaExhaustionForecast? = nil, readAt: Date? = nil,
                     failed: Bool = false, connected: Bool = true,
                     metric: QuotaMetric? = nil) -> QuotaAccountSummary {
    let window = QuotaWindowSample(key: "\(id):w\(Int(resetOffset))", title: "\(id) · 窗口",
                                   usedPercent: usedPercent, windowLength: length,
                                   resetAt: day(resetOffset), forecast: forecast)
    return QuotaAccountSummary(provider: id, metric: metric ?? .windows([window]), readAt: readAt ?? day(-60),
                               failed: failed, connected: connected, forecast: forecast)
}

private func balanceSummary(id: String, amount: Double, currency: String) -> QuotaAccountSummary {
    QuotaAccountSummary(provider: id,
                        metric: .balance(QuotaBalanceEstimate(amount: amount, currency: currency,
                                                               dailyBurn: nil, runwayDays: nil,
                                                               sampleCount: 0, unavailableReason: .tooFewSamples)),
                        readAt: day(-60), failed: false, connected: true, forecast: nil)
}

private func pointsSummary(id: String, amount: Double) -> QuotaAccountSummary {
    QuotaAccountSummary(provider: id,
                        metric: .points(QuotaPointsEstimate(amount: amount, valueText: "\(Int(amount))",
                                                             cycleText: nil)),
                        readAt: day(-60), failed: false, connected: true, forecast: nil)
}

private func headroom(_ summaries: [QuotaAccountSummary]) -> QuotaHeadroomAdvice? {
    QuotaForecastEngine.headroom(summaries: summaries, now: base, config: config)
}

private func checkComparablePool(into failures: inout [String]) {
    let cash = balanceSummary(id: "deepseek", amount: 18.37, currency: "CNY")
    let points = pointsSummary(id: "qoder", amount: 1_661)
    let notConfigured = summary(id: "zcode", usedPercent: 0, length: nil, resetOffset: 86_400,
                                metric: .unavailable(.notConfigured))
    check(!QuotaForecastEngine.isSchedulable(cash, now: base), "a balance account is not schedulable", into: &failures)
    check(!QuotaForecastEngine.isSchedulable(points, now: base), "a credits account is not schedulable", into: &failures)
    check(!QuotaForecastEngine.isSchedulable(notConfigured, now: base),
          "an unavailable account is not schedulable", into: &failures)
    // 生产现场：DeepSeek ¥18.37 / Qoder 1,661 积分 / Trae 未配置，一个都不许进 headroom。
    let alone = [cash, points, notConfigured, summary(id: "trae", usedPercent: 0, length: nil, resetOffset: 86_400,
                                                      metric: .unavailable(.noComparableQuota))]
    check(headroom(alone) == nil, "balance and points accounts must never be compared against each other", into: &failures)
    check(QuotaForecastEngine.constraints(summaries: alone, now: base, config: config).isEmpty,
          "an account without windows must not produce a constraint", into: &failures)

    // 长窗口越线 → 允许换账户；两个数都必须来自各自的长窗口。
    let tightWeekly = summary(id: "codex", usedPercent: 95, length: weekly, resetOffset: 2 * 86_400)
    let roomyGemini = summary(id: "gemini", usedPercent: 10, length: weekly, resetOffset: 2 * 86_400)
    let advice = headroom([cash, points, tightWeekly, roomyGemini])
    check(advice?.constrainedProvider == "codex", "the tight weekly window must drive the advice", into: &failures)
    check(advice?.alternativeProvider == "gemini", "the roomy weekly window must be the alternative", into: &failures)
    check(advice?.constrainedRemaining == 5, "constrainedRemaining must come from the triggering window", into: &failures)
    check(advice?.alternativeRemaining == 90,
          "alternativeRemaining must come from the alternative's own long window", into: &failures)
    check(advice?.constrainedWindowKey == "codex:w172800", "the advice must name the triggering window key", into: &failures)
    check(advice?.alternativeWindowKey == "gemini:w172800", "the advice must name the alternative window key", into: &failures)
    check(advice?.reason == .threshold, "the advice must carry the constraint reason", into: &failures)

    // 只有 5 小时窗口耗尽：只提示等重置，不建议换账户。
    let spentFiveHour = summary(id: "codex", usedPercent: 100, length: fiveHour, resetOffset: 3_600)
    check(headroom([spentFiveHour, roomyGemini]) == nil,
          "a spent five hour window must not recommend another account", into: &failures)
    let shortConstraints = QuotaForecastEngine.constraints(summaries: [spentFiveHour, roomyGemini], now: base, config: config)
    check(shortConstraints.count == 1, "the spent short window must still be reported as a constraint", into: &failures)
    check(shortConstraints.first?.allowsCrossAccountSwitch == false,
          "a short window constraint must forbid the cross-account switch", into: &failures)
    check(shortConstraints.first?.windowLength == fiveHour,
          "the constraint must carry its own window length", into: &failures)
    check(shortConstraints.first?.remainingPercent == 0, "the constraint must quote its own remaining percent", into: &failures)

    // 备选自身也会在重置前耗尽：不算备选。
    let runningOut = summary(id: "gemini", usedPercent: 10, length: weekly, resetOffset: 2 * 86_400,
                             forecast: .beforeReset(exhaustAt: day(86_400), resetAt: day(2 * 86_400),
                                                    burnRatePerMinute: 0.01))
    check(headroom([tightWeekly, runningOut]) == nil,
          "an alternative that also runs out before reset is not an alternative", into: &failures)

    // 触发窗口自身预测重置前耗尽：原因必须是 runwayBeforeReset。
    let exhaustsEarly = summary(id: "codex", usedPercent: 70, length: weekly, resetOffset: 2 * 86_400,
                                forecast: .beforeReset(exhaustAt: day(86_400), resetAt: day(2 * 86_400),
                                                       burnRatePerMinute: 0.02))
    let earlyConstraints = QuotaForecastEngine.constraints(summaries: [exhaustsEarly], now: base, config: config)
    check(earlyConstraints.first?.reason == .runwayBeforeReset,
          "a long window that runs out early is a constraint even below the threshold", into: &failures)
    check(headroom([exhaustsEarly, roomyGemini])?.reason == .runwayBeforeReset,
          "the advice must report the runway reason, not a made-up threshold", into: &failures)

    // 长度未知的窗口按短窗口处理：不确定就不建议换账户。
    let lengthUnknown = summary(id: "codex", usedPercent: 95, length: nil, resetOffset: 2 * 86_400)
    check(QuotaForecastEngine.constraints(summaries: [lengthUnknown, roomyGemini], now: base, config: config)
            .first?.allowsCrossAccountSwitch == false,
          "a window of unknown length must not trigger a cross-account switch", into: &failures)
    check(headroom([lengthUnknown, roomyGemini]) == nil,
          "an unknown length window must not recommend switching accounts", into: &failures)

    // 失败 / 过期读数不参与。
    check(headroom([summary(id: "codex", usedPercent: 95, length: weekly, resetOffset: 2 * 86_400,
                            failed: true), roomyGemini]) == nil,
          "a failed read must not produce advice", into: &failures)
    check(headroom([summary(id: "codex", usedPercent: 95, length: weekly, resetOffset: 2 * 86_400,
                            readAt: day(-4_000)), roomyGemini]) == nil,
          "a stale read must not produce advice", into: &failures)
    check(headroom([summary(id: "codex", usedPercent: 95, length: weekly, resetOffset: 2 * 86_400,
                            connected: false), roomyGemini]) == nil,
          "a disconnected account must not produce advice", into: &failures)

    // 优势不足 / 余量不足都不推荐。
    check(headroom([tightWeekly, summary(id: "gemini", usedPercent: 70, length: weekly, resetOffset: 2 * 86_400)]) == nil,
          "a 25 point advantage is not worth switching for", into: &failures)
    check(headroom([tightWeekly, summary(id: "gemini", usedPercent: 61, length: weekly, resetOffset: 2 * 86_400)]) == nil,
          "an alternative under 40 percent remaining is not roomy", into: &failures)
    // 备选只有短窗口时，不能拿短窗口的「剩 90%」顶替周额度。
    let shortOnly = summary(id: "gemini", usedPercent: 10, length: fiveHour, resetOffset: 3_600)
    check(headroom([tightWeekly, shortOnly]) == nil,
          "a short window must not stand in for a weekly quota", into: &failures)
}

private func checkConstraintOrdering(into failures: inout [String]) {
    let tightWeekly = summary(id: "codex", usedPercent: 95, length: weekly, resetOffset: 2 * 86_400)
    let spentFiveHour = summary(id: "codex", usedPercent: 100, length: fiveHour, resetOffset: 3_600)
    let roomyGemini = summary(id: "gemini", usedPercent: 10, length: weekly, resetOffset: 2 * 86_400)
    let triggered = QuotaForecastEngine.constraints(summaries: [tightWeekly, spentFiveHour, roomyGemini],
                                                    now: base, config: config)
    check(triggered.count == 2, "both over-threshold windows must be reported", into: &failures)
    check(triggered.first?.windowLength == fiveHour,
          "the spent five hour window is the most constrained by percent used", into: &failures)
    check(triggered.last?.allowsCrossAccountSwitch == true,
          "the weekly window must still be reported as switch-eligible", into: &failures)
    let advice = QuotaForecastEngine.headroom(summaries: [tightWeekly, spentFiveHour, roomyGemini],
                                              now: base, config: config)
    check(advice?.constrainedWindowKey == "codex:w172800",
          "headroom must quote the long window even when a short window is spent", into: &failures)
    check(advice?.constrainedRemaining == 5,
          "the quoted remaining must be the long window's, not the spent short one", into: &failures)
}

private func checkReasonTitles(into failures: inout [String]) {
    check(QuotaForecastUnavailable.tooFewSamples.title == "样本不足", "tooFewSamples wording", into: &failures)
    check(QuotaForecastUnavailable.nonPositiveSlope.title == "用量未持续上升", "nonPositiveSlope wording", into: &failures)
    check(QuotaForecastUnavailable.notConfigured.title == "未配置", "notConfigured wording", into: &failures)
    check(QuotaForecastUnavailable.noComparableQuota.title == "无可比较的百分比额度",
          "noComparableQuota wording", into: &failures)
    check(QuotaMetric.windows([]).title == "window", "the metric kind must be nameable", into: &failures)
    check(QuotaMetric.balance(runway(days: [], amount: 1)).title == "balance",
          "a balance metric must name its kind", into: &failures)
}

private func runAll(_ checks: [(inout [String]) -> Void]) -> Int32 {
    var failures: [String] = []
    for item in checks { item(&failures) }
    if failures.isEmpty {
        print("quota-semantics: PASS")
        return 0
    }
    for failure in failures { print("quota-semantics: FAIL \(failure)") }
    return 1
}

private func checkResetCredits(_ failures: inout [String]) {
    let now = date("2026-12-31T15:00:00Z")! // 23:00 in Shanghai.
    let epoch = now.timeIntervalSince1970

    func card(_ status: String, _ expiry: TimeInterval?) -> RateLimitResetCredit {
        RateLimitResetCredit(id: "fixture", resetType: "codexRateLimits", status: status, grantedAt: 0,
                             expiresAt: expiry, title: nil, description: nil)
    }
    func info(_ count: Int, _ rows: [RateLimitResetCredit]?) -> ResetCreditRailInfo {
        .make(.init(availableCount: count, credits: rows), now: now)
    }
    func expect(_ ok: Bool, _ reason: String) {
        if !ok { failures.append("reset credits: " + reason) }
    }

    for n in [0, 1, 3, 17] {
        let summary = RateLimitResetCreditsSummary(availableCount: n, credits: [])
        expect(summary.availableCountText == "\(n) 张", "display the reported card count even without details")
    }
    expect(RateLimitResetCreditsSummary(availableCount: -1, credits: nil).availableCountText == nil, "invalid count stays unknown")
    let next = card("available", epoch + 3600)
    let other = RateLimitResetCredit(id: "second", resetType: "codexRateLimits", status: "available", grantedAt: 0,
                                         expiresAt: epoch + 86_401, title: nil, description: nil)
    let list = ResetCreditRailCards(summary: .init(availableCount: 3, credits: [other, next, next]), now: now)
    expect(list.count == 3 && list.info(at: 0).urgent && !list.info(at: 1).urgent, "one row per available card in expiration order")
    expect(list.info(at: 2).text == "到期待核", "partial or duplicated metadata never borrows an expiry")
    expect(ResetCreditRailCards(summary: .init(availableCount: 0, credits: [next]), now: now).info(at: 0).text == "0 张", "no phantom card")
    let mixed = info(4, [card("redeemed", epoch + 60), card("redeeming", epoch + 90),
                         card("unknown", epoch + 100), card("available", epoch), card("available", nil),
                         card("available", epoch + 90_000), next])
    expect(mixed.text == "2027/01/01 00:00" && mixed.urgent, "nearest usable dated card in Shanghai, across years")
    expect(info(1, [card("available", epoch + 60)]).text == "12/31 23:01", "same-year format")
    expect(info(1, [card("available", epoch + 86_400)]).urgent, "exactly 24 hours")
    expect(!info(1, [card("available", epoch + 86_401)]).urgent, "over 24 hours")
    expect(info(0, [next]).text == "暂无可用卡", "zero count wins over stale row")
    expect(ResetCreditRailInfo.make(nil, now: now).text == "状态未知", "missing summary")
    expect(info(1, nil).text == "暂无明细" && info(1, []).text == "暂无明细", "count-only or empty rows")
    expect(info(2, [card("available", epoch - 1), card("available", epoch)]).text == "明细已到期", "expired boundary")
    expect(info(1, [card("unknown", epoch + 60)]).text == "状态待核", "unknown status")
    for expiry: TimeInterval? in [nil, -1, .nan, .infinity, epoch * 1000] {
        expect(info(1, [card("available", expiry)]).text == "到期未注明", "missing or invalid Unix seconds")
    }
    let json = #"{"id":"test","resetType":"codexRateLimits","status":"available","grantedAt":1,"expiresAt":"broken"}"#
    let decoded = try? JSONDecoder().decode(RateLimitResetCredit.self, from: Data(json.utf8))
    expect(decoded != nil && decoded?.expirationDate == nil, "invalid date must not discard the quota response")
    let explicitNull = json.replacingOccurrences(of: #""broken""#, with: "null")
    if let card = try? JSONDecoder().decode(RateLimitResetCredit.self, from: Data(explicitNull.utf8)) {
        expect(info(1, [card]).text == "无到期时间", "explicit protocol null means no expiration")
        expect(info(2, [card]).text != "无到期时间", "partial details cannot confirm all cards have no expiry")
        let encoded = try? JSONEncoder().encode(card)
        expect(encoded.flatMap { try? JSONDecoder().decode(RateLimitResetCredit.self, from: $0) } == card,
               "explicit null survives Codable round trip")
    } else { failures.append("reset credits: null expiry did not decode") }
}

exit(runAll([checkAccountClass, checkWindowLength, checkMetricClassification, checkBalanceEstimate,
             checkBalanceSampling, checkPace, checkComparablePool, checkConstraintOrdering,
             checkReasonTitles, checkResetCredits]))
