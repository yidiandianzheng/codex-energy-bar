import Foundation

/// 数据内核回归：每日归档 / 成本 / 导出 / 耗尽预测 / 告警 / 调度建议。
/// 只依赖 Foundation + UsageHistory.swift + QuotaForecast.swift，
/// 因此既能挂进 App 的 --self-test，也能由 scripts/test-usage-insights.sh 独立编译运行。
enum UsageInsightsSelfTest {
    private static func check(_ condition: @autoclosure () -> Bool, _ message: String,
                              into failures: inout [String]) {
        if !condition() { failures.append(message) }
    }

    static func check(into failures: inout [String]) {
        checkHistory(into: &failures)
        checkCost(into: &failures)
        checkExport(into: &failures)
        checkForecast(into: &failures)
        checkBalanceEstimate(into: &failures)
        checkAlertsAndHeadroom(into: &failures)
    }

    // MARK: - 归档

    private static func checkHistory(into failures: inout [String]) {
        // UTC 2025-11-07 17:00 已是上海 11-08 01:00；用 UTC 日键会把今天记到昨天。
        let shanghaiMorning = Date(timeIntervalSince1970: 1_762_534_800) // 2025-11-07 17:00 UTC
        check(UsageHistoryStore.dayKey(shanghaiMorning) == "2025-11-08",
              "day key must use Asia/Shanghai local date", into: &failures)

        let directory = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("compute-ring-usage-selftest-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let day1 = Date(timeIntervalSince1970: 1_762_560_000)
        let day2 = day1.addingTimeInterval(86_400)
        let first = observation(source: "codex", model: "gpt-5", input: 1000, output: 200, cache: 300, turns: 4, at: day1)
        let archive1 = UsageHistoryStore.capture([first], now: day1, directory: directory)
        check(archive1.days.count == 1, "first capture should create one day", into: &failures)

        let second = observation(source: "codex", model: "gpt-5", input: 2500, output: 500, cache: 800, turns: 9, at: day2)
        let day1Key = UsageHistoryStore.dayKey(day1)
        let day2Key = UsageHistoryStore.dayKey(day2)
        check(day1Key != day2Key, "test fixtures must span two local days", into: &failures)
        let archive2 = UsageHistoryStore.capture([second], now: day2, directory: directory)
        check(archive2.days.count == 2, "crossing midnight must archive, never clear", into: &failures)
        check(archive2.days[day1Key]?.totalTokens == 1200, "yesterday's totals must survive", into: &failures)
        check(archive2.days[day2Key]?.totalTokens == 3000, "today's totals should be current", into: &failures)

        // 来源给的是当日累计值：同 key 覆盖，不能每 30 秒轮询就翻一倍。
        let refreshed = observation(source: "codex", model: "gpt-5", input: 2600, output: 520, cache: 800, turns: 10, at: day2)
        let archive3 = UsageHistoryStore.capture([refreshed], now: day2.addingTimeInterval(30), directory: directory)
        check(archive3.days[day2Key]?.totalTokens == 3120,
              "cumulative snapshots overwrite instead of accumulating", into: &failures)

        let loaded = UsageHistoryStore.load(directory: directory)
        check(loaded == archive3, "archive round-trip through JSON must be lossless", into: &failures)

        var pruned = archive3
        pruned.days["2099-01-01"] = UsageHistoryDay(date: "2099-01-01", observations: [:])
        pruned.days["2000-01-01"] = UsageHistoryDay(date: "2000-01-01", observations: [:])
        UsageHistoryStore.prune(&pruned, now: day2)
        check(pruned.days["2099-01-01"] == nil, "future dates must be dropped", into: &failures)
        check(pruned.days["2000-01-01"] == nil, "dates beyond 730-day retention must be dropped", into: &failures)
        check(pruned.days.count == 2, "valid days must survive pruning", into: &failures)

        check(UsageHistoryStore.series(archive3, days: 1, now: day2).count == 1,
              "series should respect the requested window", into: &failures)
        check(UsageHistoryStore.series(archive3, days: 30, now: day2).last?.totalTokens == 3120,
              "series should end on the most recent day", into: &failures)
    }

    // MARK: - 成本

    private static func checkCost(into failures: inout [String]) {
        let price = UsageHistoryPrice(inputMissUSD: 10, inputHitUSD: 1, outputUSD: 40)
        // input=1000 中 300 命中缓存：700*10 + 300*1 + 200*40 = 15300 / 1e6 = 0.0153
        let cost = UsageCostEstimator.costUSD(inputTokens: 1000, outputTokens: 200,
                                              cachedInputTokens: 300, price: price)
        check(cost.map { abs($0 - 0.0153) < 1e-9 } ?? false,
              "cache-hit tokens must not be billed at the miss price", into: &failures)
        check(UsageCostEstimator.costUSD(inputTokens: 1000, outputTokens: 200,
                                         cachedInputTokens: 300, price: nil) == nil,
              "unpriced models must return nil, never zero", into: &failures)
        let clamped = UsageCostEstimator.costUSD(inputTokens: 100, outputTokens: 0,
                                                 cachedInputTokens: 999, price: price)
        check(clamped.map { abs($0 - 0.0001) < 1e-9 } ?? false,
              "cache hits cannot exceed total input tokens", into: &failures)

        let noCache = observation(source: "codex", model: "m", input: 100, output: 20, cache: 0, turns: 1, at: Date())
        check(noCache.cacheHitPercent == nil, "missing cache data must be nil, not 0%", into: &failures)
        let withCache = observation(source: "codex", model: "m", input: 100, output: 20, cache: 25, turns: 1, at: Date())
        check(withCache.cacheHitPercent.map { abs($0 - 25) < 1e-9 } ?? false,
              "cache hit rate should be read / input", into: &failures)
    }

    // MARK: - 导出

    private static func checkExport(into failures: inout [String]) {
        let at = Date(timeIntervalSince1970: 1_762_560_000)
        let day = UsageHistoryDay(date: UsageHistoryStore.dayKey(at), observations: [
            "codex|gpt-5": observation(source: "codex", model: "gpt-5", input: 10, output: 2,
                                       cache: 1, turns: 1, at: at, cost: 0.5),
        ])
        let archive = UsageHistoryArchive(schemaVersion: 1, pricingRevision: "test",
                                          days: [day.date: day], updatedAt: at)
        let csv = UsageHistoryExport.csvText(archive)
        check(csv.hasPrefix("\u{FEFF}date,source,model"), "CSV needs UTF-8 BOM and header", into: &failures)
        check(csv.contains("\r\n"), "CSV must use RFC 4180 CRLF", into: &failures)
        check(csv.contains("0.50000000"), "CSV cost must keep fixed precision", into: &failures)
        check(UsageHistoryExport.jsonData(archive) != nil, "JSON export must be encodable", into: &failures)
        check(UsageHistoryExport.csvCell("=SUM(A1)") == "'=SUM(A1)",
              "CSV cells must neutralise formula injection", into: &failures)
        check(UsageHistoryExport.csvCell("a,b") == "\"a,b\"", "CSV cells must quote commas", into: &failures)
        check(UsageHistoryExport.csvCell("a\"b") == "\"a\"\"b\"", "CSV cells must escape quotes", into: &failures)
    }

    // MARK: - 耗尽预测

    private static func checkForecast(into failures: inout [String]) {
        let base = Date(timeIntervalSince1970: 1_762_560_000)
        let reset = base.addingTimeInterval(10_800) // 3 小时后重置
        let key = QuotaForecastEngine.windowKey(provider: "codex", window: "5h")
        check(key == "codex:5h", "window key must include provider and window", into: &failures)

        func sample(_ index: Int, _ used: Double) -> QuotaForecastSample {
            QuotaForecastSample(at: base.addingTimeInterval(Double(index) * 300),
                                usedPercent: used, resetAt: reset)
        }
        func append(_ values: [Double]) -> [String: [QuotaForecastSample]] {
            var history: [String: [QuotaForecastSample]] = [:]
            for (index, value) in values.enumerated() {
                QuotaForecastEngine.append(sample(index, value), to: &history, windowKey: key)
            }
            return history
        }
        func forecast(_ history: [String: [QuotaForecastSample]], now: Date,
                      failed: Bool = false) -> QuotaExhaustionForecast {
            QuotaForecastEngine.forecast(windowKey: key, history: history, readFailed: failed,
                                         now: now, config: .default)
        }

        let tooFew = append([50, 52, 54])
        check(forecast(tooFew, now: base.addingTimeInterval(601)).unavailableReason == .tooFewSamples,
              "three samples must not produce a forecast", into: &failures)

        var shortSpan: [String: [QuotaForecastSample]] = [:]
        for (index, value) in [50.0, 52.0, 54.0, 56.0].enumerated() {
            QuotaForecastEngine.append(QuotaForecastSample(at: base.addingTimeInterval(Double(index) * 60),
                                                           usedPercent: value, resetAt: reset),
                                       to: &shortSpan, windowKey: key)
        }
        check(forecast(shortSpan, now: base.addingTimeInterval(181)).unavailableReason == .spanTooShort,
              "samples spanning under 15 minutes must not produce a forecast", into: &failures)

        let flat = append([50, 50, 50, 50, 50, 50])
        check(forecast(flat, now: base.addingTimeInterval(1_501)).unavailableReason == .nonPositiveSlope,
              "flat usage must not produce a forecast", into: &failures)
        let falling = append([60, 58, 56, 54, 52, 50])
        // 每步下降 ≥1 点会被判定为周期重置并清空历史，同样不得产生预测。
        check(forecast(falling, now: base.addingTimeInterval(1_501)).unavailableReason != nil,
              "falling usage must never produce a forecast", into: &failures)

        let rising = append([50, 52, 54, 56, 58, 60])
        let now = base.addingTimeInterval(1_501)
        if case .beforeReset(let exhaustAt, let resetAt, let rate) = forecast(rising, now: now) {
            check(abs(rate - 0.4) < 1e-6, "burn rate should be 0.4 points/minute", into: &failures)
            check(abs(exhaustAt.timeIntervalSince(base.addingTimeInterval(1_500)) - 6_000) < 1,
                  "exhaustion should be 100 minutes after the last sample", into: &failures)
            check(resetAt == reset, "forecast must carry the original reset time", into: &failures)
        } else {
            failures.append("rising usage should predict exhaustion before reset")
        }
        check(forecast(rising, now: base.addingTimeInterval(2_101)).unavailableReason == .staleReading,
              "readings older than 10 minutes must not produce a forecast", into: &failures)
        check(forecast(rising, now: now, failed: true).unavailableReason == .readFailed,
              "failed reads must suppress every forecast for that provider", into: &failures)

        var exhausted = rising
        QuotaForecastEngine.append(QuotaForecastSample(at: now, usedPercent: 100, resetAt: reset),
                                   to: &exhausted, windowKey: key)
        check(forecast(exhausted, now: now).unavailableReason == .alreadyExhausted,
              "a fully used window must not produce a forecast", into: &failures)
        check(forecast(rising, now: reset.addingTimeInterval(1)).unavailableReason == .staleReading,
              "a reset that has passed must not produce a forecast", into: &failures)

        // 周期切换：重置漂移 >15 分钟、用量下降 ≥1 点、越过重置时刻。
        var drifted = rising
        QuotaForecastEngine.append(QuotaForecastSample(at: now, usedPercent: 62,
                                                       resetAt: reset.addingTimeInterval(1_200)),
                                   to: &drifted, windowKey: key)
        check(drifted[key]?.count == 1, "a moved reset time starts a new period", into: &failures)
        var dropped = rising
        QuotaForecastEngine.append(QuotaForecastSample(at: now, usedPercent: 58, resetAt: reset),
                                   to: &dropped, windowKey: key)
        check(dropped[key]?.count == 1, "a usage drop of one point starts a new period", into: &failures)
        var jitter = rising
        QuotaForecastEngine.append(QuotaForecastSample(at: now, usedPercent: 61,
                                                       resetAt: reset.addingTimeInterval(2)),
                                   to: &jitter, windowKey: key)
        check(jitter[key]?.count == 7, "a two-second reset jitter stays in the same period", into: &failures)
        var outOfOrder = rising
        QuotaForecastEngine.append(QuotaForecastSample(at: base, usedPercent: 99, resetAt: reset),
                                   to: &outOfOrder, windowKey: key)
        check(outOfOrder[key]?.count == 6, "out-of-order samples must be rejected, not cleared", into: &failures)

        // pace 第二意见：按窗口实际长度算。5 小时窗口过去一半时，已用 60% 属于偏快。
        let fiveHours: TimeInterval = 5 * 3_600
        let paceNow = reset.addingTimeInterval(-9_000)
        check(QuotaForecastEngine.pace(usedPercent: 70, resetAt: reset, windowLength: fiveHours,
                                      now: paceNow).label == "slowDown",
              "used% well above elapsed% should say slow down", into: &failures)
        check(QuotaForecastEngine.pace(usedPercent: 20, resetAt: reset, windowLength: fiveHours,
                                      now: paceNow).label == "speedUp",
              "used% well below elapsed% should say room to spare", into: &failures)
        check(QuotaForecastEngine.pace(usedPercent: 50, resetAt: reset, windowLength: fiveHours,
                                      now: paceNow).label == "onTrack",
              "used% near elapsed% should be on track", into: &failures)
        check(QuotaForecastEngine.pace(usedPercent: 0, resetAt: reset, windowLength: fiveHours,
                                      now: paceNow).label == "unknown",
              "zero usage must not invent a pace verdict", into: &failures)

        // 周额度必须按 7 天而不是 5 小时算：周期第 1 天已用 60% 明显偏快，
        // 若沿用固定 5 小时假设，起点会被算到过去、 elapsed 归零后误判。
        let week: TimeInterval = 7 * 86_400
        let weeklyReset = base.addingTimeInterval(week)
        let early = QuotaForecastEngine.pace(usedPercent: 60, resetAt: weeklyReset, windowLength: week,
                                             now: weeklyReset.addingTimeInterval(-6 * 86_400))
        check(early.label == "slowDown", "day one of a weekly window at 60% used is ahead of pace", into: &failures)
        check(abs(early.elapsedPercent - 100 / 7) < 0.01, "weekly pace must divide the period into seven days", into: &failures)
        let late = QuotaForecastEngine.pace(usedPercent: 70, resetAt: weeklyReset, windowLength: week,
                                           now: weeklyReset.addingTimeInterval(-86_400))
        check(late.label == "speedUp", "day six of a weekly window at 70% used still has room", into: &failures)
        check(late.windowLengthText.contains("7 天"), "pace should say which window it measured", into: &failures)

        // 窗口长度未知：明确 unknown，绝不退回 5 小时假设。
        let unknownLength = QuotaForecastEngine.pace(usedPercent: 60, resetAt: weeklyReset,
                                                     windowLength: nil,
                                                     now: weeklyReset.addingTimeInterval(-6 * 86_400))
        check(unknownLength.label == "unknown", "an unknown window length must not fall back to five hours", into: &failures)
        check(unknownLength.windowLengthText.contains("未知"), "an unknown window length should be stated in words", into: &failures)
    }

    // MARK: - 余额估算

    private static func checkBalanceEstimate(into failures: inout [String]) {
        let base = Date(timeIntervalSince1970: 1_762_560_000)
        func sample(_ daysAgo: Double, _ amount: Double) -> QuotaBalanceSample {
            QuotaBalanceSample(at: base.addingTimeInterval(-daysAgo * 86_400), amount: amount)
        }
        func runway(_ samples: [QuotaBalanceSample], _ amount: Double) -> QuotaBalanceEstimate {
            QuotaForecastEngine.balanceRunway(samples: samples, amount: amount, currency: "¥", now: base)
        }

        // 3 天前 60、今天 42：净消耗 18 / 3 天 = 6 每天，42 够 7 天。
        let steady = runway([sample(3, 60), sample(1, 50), sample(0, 42)], 42)
        check(steady.unavailableReason == nil, "a steady three-day decline should be estimable", into: &failures)
        check(steady.dailyBurn.map { abs($0 - 6) < 1e-9 } ?? false,
              "daily burn should divide the net decline by whole days", into: &failures)
        check(steady.runwayDays.map { abs($0 - 7) < 1e-9 } ?? false,
              "runway should be the amount over the daily burn", into: &failures)

        check(runway([], 42).unavailableReason == .tooFewSamples, "no history must not invent a runway", into: &failures)
        check(runway([sample(0, 42)], 42).unavailableReason == .tooFewSamples, "one sample must not invent a runway", into: &failures)
        check(runway([sample(0.5, 46), sample(0, 42)], 42).unavailableReason == .spanTooShort,
              "a sub-day span must not be extrapolated", into: &failures)
        check(runway([sample(3, 42), sample(0, 42)], 42).unavailableReason == .nonPositiveSlope,
              "a flat balance has no measurable burn", into: &failures)
        check(runway([sample(3, 30), sample(0, 42)], 42).unavailableReason == .nonPositiveSlope,
              "a top-up must not be read as a negative burn", into: &failures)
        check(runway([sample(6, 60), sample(3, 42)], 42).unavailableReason == .staleReading,
              "a two-day-old balance must not drive a runway", into: &failures)
        check(runway([sample(3, 60), sample(0, 42)], 0).unavailableReason == .alreadyExhausted,
              "an empty balance is exhausted, never infinite", into: &failures)
        check(runway([sample(3, 60), sample(0, 42)], .nan).unavailableReason == .nonFiniteResult,
              "a broken balance parse must not produce a runway", into: &failures)
        check(runway([sample(30, 500), sample(3, 60), sample(0, 42)], 42).dailyBurn.map { abs($0 - 6) < 1e-9 } ?? false,
              "only the recent seven days may feed the estimate", into: &failures)

        var history: [String: [QuotaBalanceSample]] = [:]
        QuotaForecastEngine.appendBalance(sample(0, 42), to: &history, accountKey: "deepseek")
        QuotaForecastEngine.appendBalance(sample(3, 60), to: &history, accountKey: "deepseek")
        check(history["deepseek"]?.count == 1, "out-of-order balance samples must be rejected, not resorted", into: &failures)
    }

    // MARK: - 告警与调度

    private static func checkAlertsAndHeadroom(into failures: inout [String]) {
        let a = QuotaForecastEngine.alerts(previous: nil, current: ["codex:5h": 82])
        check(a.count == 1 && a[0].level == 1 && a[0].kind == "threshold80",
              "crossing 20% remaining should raise one warning", into: &failures)
        check(QuotaForecastEngine.alerts(previous: ["codex:5h": 82], current: ["codex:5h": 84]).isEmpty,
              "staying above a threshold must not re-alert", into: &failures)
        let b = QuotaForecastEngine.alerts(previous: ["codex:5h": 79], current: ["codex:5h": 96])
        check(b.count == 1 && b[0].level == 2,
              "jumping past two tiers should emit only the highest alert", into: &failures)
        let c = QuotaForecastEngine.alerts(previous: ["codex:5h": 96], current: ["codex:5h": 100])
        check(c.count == 1 && c[0].level == 3, "exhaustion should be its own alert tier", into: &failures)
        check(QuotaForecastEngine.alerts(previous: nil, current: ["codex:5h": Double.nan]).isEmpty,
              "non-finite readings must not raise alerts", into: &failures)

        let now = Date(timeIntervalSince1970: 1_762_560_000)
        let week: TimeInterval = 7 * 86_400
        let fiveHours: TimeInterval = 5 * 3_600
        let reset = now.addingTimeInterval(10_800)
        let weeklyReset = now.addingTimeInterval(week)

        func window(_ provider: String, _ used: Double, length: TimeInterval?, resetAt: Date?,
                    window id: String = "weekly",
                    forecast: QuotaExhaustionForecast? = nil) -> QuotaWindowSample {
            QuotaWindowSample(key: QuotaForecastEngine.windowKey(provider: provider, window: id),
                              title: "\(provider) · \(id)", usedPercent: used, windowLength: length,
                              resetAt: resetAt, forecast: forecast)
        }
        func summary(_ provider: String, _ metric: QuotaMetric, readAt: Date? = now,
                     failed: Bool = false, connected: Bool = true,
                     forecast: QuotaExhaustionForecast? = nil) -> QuotaAccountSummary {
            QuotaAccountSummary(provider: provider, metric: metric, readAt: readAt, failed: failed,
                                connected: connected, forecast: forecast)
        }
        func headroom(_ summaries: [QuotaAccountSummary]) -> QuotaHeadroomAdvice? {
            QuotaForecastEngine.headroom(summaries: summaries, now: now)
        }

        let codexTight = summary("codex", .windows([window("codex", 92, length: week, resetAt: weeklyReset)]))
        let roomy = summary("gemini", .windows([window("gemini", 30, length: week, resetAt: weeklyReset)]))
        let advice = headroom([codexTight, roomy])
        check(advice?.alternativeProvider == "gemini",
              "a low-quota account should recommend a roomier one", into: &failures)
        check(advice.map { abs($0.constrainedRemaining - 8) < 1e-9 && abs($0.alternativeRemaining - 70) < 1e-9 } ?? false,
              "headroom advice must carry both remaining percentages", into: &failures)
        check(advice?.constrainedWindowKey == "codex:weekly" && advice?.alternativeWindowKey == "gemini:weekly",
              "headroom advice must name the windows it actually compared", into: &failures)
        check(advice?.constrainedRemaining == 8 && advice?.alternativeRemaining == 70,
              "headroom advice must quote the compared windows themselves", into: &failures)
        check(headroom([summary("codex", .windows([window("codex", 60, length: week, resetAt: weeklyReset)])), roomy]) == nil,
              "no advice when the tightest account is still comfortable", into: &failures)
        check(headroom([codexTight, summary("gemini", .windows([window("gemini", 65, length: week, resetAt: weeklyReset)]))]) == nil,
              "an alternative with under 40% remaining must be rejected", into: &failures)
        check(headroom([codexTight, summary("gemini", .windows([window("gemini", 30, length: week, resetAt: weeklyReset)]),
                                            readAt: now.addingTimeInterval(-900))]) == nil,
              "stale accounts must never drive a switching recommendation", into: &failures)
        check(headroom([codexTight, summary("gemini", .windows([window("gemini", 30, length: week, resetAt: weeklyReset)]),
                                            failed: true)]) == nil,
              "failed accounts must never drive a switching recommendation", into: &failures)
        check(headroom([codexTight, summary("gemini", .unavailable(.notConfigured))]) == nil,
              "an unconfigured account must not read as 100% remaining", into: &failures)

        // 只有 5 小时窗口耗尽：等本窗口重置即可，不能建议换账户。
        let spentFiveHour = summary("codex", .windows([window("codex", 100, length: fiveHours, resetAt: reset, window: "5h")]))
        check(headroom([spentFiveHour, roomy]) == nil,
              "a spent five-hour window must not recommend switching accounts", into: &failures)
        let shortConstraint = QuotaForecastEngine.constraints(summaries: [spentFiveHour, roomy], now: now).first
        check(shortConstraint?.allowsCrossAccountSwitch == false && shortConstraint?.windowLength == fiveHours,
              "a short-window constraint should still be reported, flagged as wait-for-reset only", into: &failures)

        // 余额 / 积分账户没有百分比余量，过去被当成 0% 已用、100% 余量而「推荐改用 DeepSeek」。
        let deepseek = summary("deepseek", .balance(QuotaBalanceEstimate(amount: 18.37, currency: "¥",
                                                                        dailyBurn: nil, runwayDays: nil,
                                                                        sampleCount: 0,
                                                                        unavailableReason: .tooFewSamples)))
        check(deepseek.mostConstrainedUsedPercent == nil && !deepseek.metric.isCrossAccountComparable,
              "a cash-balance account must have no percentage headroom", into: &failures)
        check(headroom([codexTight, deepseek]) == nil,
              "a cash-balance account must never be a switching target", into: &failures)
        let qoder = summary("qoder", .points(QuotaPointsEstimate(amount: 1_661, valueText: "1,661", cycleText: "本月")))
        check(headroom([codexTight, qoder]) == nil,
              "a credits account must never be a switching target", into: &failures)
        check(QuotaForecastEngine.constraints(summaries: [deepseek, qoder], now: now).isEmpty,
              "balance and points accounts must not produce window constraints", into: &failures)

        // 同一账户既有 5 小时也有周额度时，剩余百分比必须来自触发建议的那个窗口。
        let bothWindows = summary("codex", .windows([
            window("codex", 100, length: fiveHours, resetAt: reset, window: "5h"),
            window("codex", 88, length: week, resetAt: weeklyReset),
        ]))
        let mixed = headroom([bothWindows, roomy])
        check(mixed?.constrainedWindowKey == "codex:weekly" && mixed?.constrainedRemaining == 12,
              "advice must quote the long window that triggered it, not the spent five-hour one", into: &failures)

        let before = QuotaExhaustionForecast.beforeReset(exhaustAt: now.addingTimeInterval(600),
                                                          resetAt: now.addingTimeInterval(3_600),
                                                          burnRatePerMinute: 1)
        let runningOut = summary("gemini", .windows([window("gemini", 30, length: week, resetAt: weeklyReset,
                                                            forecast: before)]))
        check(headroom([codexTight, runningOut]) == nil,
              "an alternative that itself runs out before reset must be rejected", into: &failures)
        let tightWeekly = summary("codex", .windows([window("codex", 70, length: week, resetAt: weeklyReset,
                                                            forecast: before)]))
        let forecastTrigger = headroom([tightWeekly, roomy])
        check(forecastTrigger?.alternativeProvider == "gemini",
              "a before-reset forecast should trigger advice even at 70% used", into: &failures)
        check(forecastTrigger?.reason == .runwayBeforeReset,
              "a forecast-driven trigger must be reported as such", into: &failures)
    }

    // MARK: - 辅助

    private static func observation(source: String, model: String, input: Int, output: Int,
                                    cache: Int, turns: Int, at: Date,
                                    cost: Double? = nil) -> UsageHistoryObservation {
        UsageHistoryObservation(source: source, model: model, inputTokens: input, outputTokens: output,
                                cachedInputTokens: cache, turnCount: turns, costUSD: cost,
                                samples: 1, updatedAt: at)
    }
}
