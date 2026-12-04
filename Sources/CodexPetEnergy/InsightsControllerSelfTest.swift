import Foundation

/// 协调器接线回归：读数 → 时序 → 预测 / 告警 / 调度 → 归档落盘 → 重启恢复。
/// 只用临时目录构造的假读数，不读真实账户或会话日志。
@MainActor enum InsightsControllerSelfTest {
    static func check(into failures: inout [String]) {
        func expect(_ value: Bool, _ text: String) { if !value { failures.append("insights-controller: " + text) } }

        let directory = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("compute-ring-controller-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let base = Date(timeIntervalSince1970: 1_762_560_000)
        let reset = base.addingTimeInterval(10_800)
        let totals = ProjectUsageTotals(inputTokens: 1000, outputTokens: 200, reasoningTokens: 0,
                                        cachedInputTokens: 300, turnCount: 4, maximumTurnTokens: 0)

        // 6 个连续读数，每 5 分钟 +2 个百分点；第 4 个起满足 15 分钟跨度门槛。
        let controller = UsageInsightsController(persists: true, directory: directory)
        var snapshot = UsageInsightsSnapshot.empty
        for index in 0..<6 {
            let at = base.addingTimeInterval(Double(index) * 300)
            let remaining = 50 - index * 2
            let reading = Self.reading("codex", "Codex", remaining: remaining,
                                       resetAt: reset, updatedAt: at)
            snapshot = controller.record(readings: [reading], projectTotals: totals,
                                          now: at.addingTimeInterval(1))
        }
        let key = QuotaForecastEngine.windowKey(provider: "codex", window: "5h")
        expect(snapshot.forecasts[key]?.isBeforeReset == true,
               "rising usage should predict exhaustion before reset")
        expect(snapshot.dayCount == 1, "daily archive should contain today")
        expect(snapshot.todayTokens == 1200, "archive should store the cumulative local token total")
        controller.flushPendingWrites()
        expect(UsageHistoryStore.load(directory: directory).days.count == 1,
               "archive must survive on disk")
        expect(UsageHistoryExport.csvText(snapshot.archive).contains("0"),
               "exported CSV should be readable without a live app")
        expect(snapshot.pace[key] != nil, "pace verdict should accompany the forecast")
        expect(snapshot.windowTitles[key] == "Codex · 5小时", "window titles should be human readable")

        // 重启后从磁盘恢复读数序列，仍能给出预测（竞品两家都缺这一步）。
        let restored = UsageInsightsController(persists: true, directory: directory)
        let afterRestart = restored.record(readings: [Self.reading("codex", "Codex", remaining: 40,
                                                                  resetAt: reset,
                                                                  updatedAt: base.addingTimeInterval(1_500))],
                                           projectTotals: totals, now: base.addingTimeInterval(1_501))
        expect(afterRestart.forecasts[key]?.isBeforeReset == true,
               "prediction should continue after an app restart")
        restored.flushPendingWrites()

        // 失败读数不进样本，也不产生预测或调度依据。
        let failed = UsageInsightsController(persists: false, directory: directory)
        let failedSnapshot = failed.record(readings: [Self.reading("codex", "Codex", remaining: 5,
                                                                   resetAt: reset, updatedAt: base,
                                                                   state: .failed("读取失败"))],
                                           projectTotals: nil, now: base)
        expect(failedSnapshot.forecasts.isEmpty, "failed readings must not create forecast samples")
        expect(failedSnapshot.headroom == nil, "failed readings must not drive switching advice")

        // 低余量 + 宽裕账户 → 跨账户调度建议。只有周这类长窗口才允许换账户，
        // 所以这里给两边都配 7 天窗口（另见下面的 5 小时对照）。
        let advisory = UsageInsightsController(persists: false, directory: directory)
        let tight = Self.weeklyReading("codex", "Codex", remaining: 8, resetAt: reset, updatedAt: base)
        let roomy = Self.weeklyReading("gemini", "Gemini", remaining: 70, resetAt: reset, updatedAt: base)
        let advised = advisory.record(readings: [tight, roomy], projectTotals: nil, now: base.addingTimeInterval(1))
        expect(advised.headroom?.alternativeProvider == "gemini",
               "a constrained account should recommend a roomier one")
        expect(advised.headroom?.constrainedWindowKey == "codex:weekly",
               "the advice must come from the weekly window, not an account-level average")
        expect(!advised.alerts.isEmpty, "crossing the 20%-remaining threshold should raise an alert")

        // 建议算法：有数据时改用动态分，无数据时退回静态规则。
        let enhanced = AIUsageAdvisor.advise(readings: [tight, roomy], now: base.addingTimeInterval(1),
                                             insights: advised)
        expect(enhanced.headline == "建议改用Gemini", "headroom advice should drive the headline")
        let legacy = AIUsageAdvisor.advise(readings: [tight, roomy], now: base.addingTimeInterval(1),
                                           insights: .empty)
        expect(legacy == AIUsageAdvisor.advise(readings: [tight, roomy], now: base.addingTimeInterval(1)),
               "empty insights must fall back to the original static rule")

        // 周额度才允许建议换账户：同样的余量摆在 5 小时窗口上只该提示等重置。
        let shortOnly = UsageInsightsController(persists: false, directory: directory)
        let shortTight = Self.reading("codex", "Codex", remaining: 8, resetAt: reset, updatedAt: base)
        let shortSnapshot = shortOnly.record(readings: [shortTight, roomy], projectTotals: nil,
                                             now: base.addingTimeInterval(1))
        expect(shortSnapshot.headroom == nil, "a spent five-hour window must not recommend switching accounts")
        expect(shortSnapshot.windowWaitHint?.windowKey == "codex:5h",
               "a short-window constraint should surface as a wait-for-reset hint")
        let shortAdvice = AIUsageAdvisor.advise(readings: [shortTight, roomy], now: base.addingTimeInterval(1),
                                                insights: shortSnapshot)
        expect(shortAdvice.headline != "建议改用Gemini", "the five-hour hint must not be dressed up as a switch")
        expect(shortAdvice.detail.contains("不必换账户"),
               "the five-hour advice should tell the user to wait for the window reset")

        // 余额 / 积分账户没有百分比余量，绝不进跨账户调度池。
        let mixed = UsageInsightsController(persists: false, directory: directory)
        let weeklyTight = Self.weeklyReading("codex", "Codex", remaining: 8, resetAt: reset, updatedAt: base)
        let cash = Self.plainAccount("deepseek", "DeepSeek", valueText: "18.37", unitPrefix: "¥",
                                     numericValue: 18.37, currency: "CNY", updatedAt: base)
        let credits = Self.plainAccount("qoder", "Qoder", valueText: "1,661",
                                       numericValue: 1_661, updatedAt: base)
        let mixedSnapshot = mixed.record(readings: [weeklyTight, cash, credits],
                                         projectTotals: nil, now: base.addingTimeInterval(1))
        expect(mixedSnapshot.headroom == nil, "a balance or credits account must never be a switching target")
        expect(mixedSnapshot.metrics["deepseek"]?.isCrossAccountComparable == false,
               "a cash-balance account must not be cross-account comparable")
        expect(mixedSnapshot.metrics["deepseek"]?.balance?.runwayDays == nil,
               "without burn history a balance must stay unestimated instead of claiming a runway")
        expect(mixedSnapshot.metrics["qoder"]?.points?.valueText == "1,661",
               "credits should keep their own amount, never a percentage")
        expect(mixedSnapshot.metrics["codex"]?.mostConstrainedUsedPercent == 92,
               "a weekly window must still read as 92% used")
        let mixedAdvice = AIUsageAdvisor.advise(readings: [weeklyTight, cash, credits],
                                                now: base.addingTimeInterval(1), insights: mixedSnapshot)
        expect(!mixedAdvice.detail.contains("建议改用"),
               "no switching wording when no comparable account exists")
        expect(mixedAdvice.detail.contains("无法估算"),
               "DeepSeek should show the balance and say the burn cannot be estimated")
    }

    private static func reading(_ id: String, _ title: String, remaining: Int,
                                 resetAt: Date, updatedAt: Date,
                                 state: BalanceState = .ok) -> BalanceReading {
        windowReading(id, title, remaining: remaining, resetAt: resetAt, updatedAt: updatedAt,
                      window: "5h", windowTitle: "5小时", windowLengthMins: nil, state: state)
    }

    /// 周额度读数：7 天窗口，带明确的 durationMins。
    private static func weeklyReading(_ id: String, _ title: String, remaining: Int,
                                      resetAt: Date, updatedAt: Date) -> BalanceReading {
        windowReading(id, title, remaining: remaining, resetAt: resetAt, updatedAt: updatedAt,
                      window: "weekly", windowTitle: "账户 · 周额度", windowLengthMins: 10_080, state: .ok)
    }

    private static func windowReading(_ id: String, _ title: String, remaining: Int,
                                      resetAt: Date, updatedAt: Date, window: String,
                                      windowTitle: String, windowLengthMins: Int?,
                                      state: BalanceState) -> BalanceReading {
        BalanceReading(id: id, title: title, systemImage: "circle",
                       valueText: "\(remaining)", unitPrefix: nil, unitSuffix: "%",
                       caption: nil, detail: nil, percent: remaining,
                       windows: [BalanceWindowReading(id: window, title: windowTitle,
                                                       remainingPercent: remaining,
                                                       resetAt: resetAt, isPrimary: true,
                                                       durationMins: windowLengthMins)],
                       state: state, sourceURL: nil, updatedAt: updatedAt)
    }

    /// 余额 / 积分账户：只有金额文本，没有任何百分比窗口。
    private static func plainAccount(_ id: String, _ title: String, valueText: String,
                                     unitPrefix: String? = nil, numericValue: Double? = nil,
                                     currency: String? = nil, updatedAt: Date) -> BalanceReading {
        BalanceReading(id: id, title: title, systemImage: "circle",
                       valueText: valueText, unitPrefix: unitPrefix, unitSuffix: nil,
                       caption: nil, detail: nil, percent: nil, windows: [],
                       state: .ok, sourceURL: nil, updatedAt: updatedAt,
                       numericValue: numericValue, currency: currency)
    }
}
