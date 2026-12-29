import Foundation

// 账户额度语义分类：把「百分比窗口 / 现金余额 / 积分 / 不可用」四类分开。
// 只有百分比窗口可以跨账户横向比较；余额与积分没有可比的分母，
// 「没有额度窗口」绝不能读成「已用 0%」。分类表集中在这一处，
// 新增账户先写进表里，不要靠页面文案反推。

enum QuotaAccountClass: String, Codable, Equatable {
    /// 百分比窗口额度（5 小时 / 7 天 / 30 天），可跨账户比较
    case percentWindow
    /// 现金余额（¥ / $），只按自身消耗估天数
    case cashBalance
    /// 积分池，只展示，不参与调度
    case credits
    /// 读取失败 / 未配置 / 已过期，不参与任何判断
    case unavailable
}

enum QuotaSemantics {
    /// 已知账户的额度类型。按 id 命中，命中不了再按数据形态兜底判断。
    static let cashBalanceIDs: Set<String> = ["deepseek"]
    static let creditsIDs: Set<String> = ["workbuddy", "workbuddyintl", "dumate", "qwenwork", "qoder", "trae"]

    static func accountClass(for reading: BalanceReading) -> QuotaAccountClass {
        guard case .ok = reading.state else { return .unavailable }
        if cashBalanceIDs.contains(reading.id) {
            // 负数与 NaN 不是可用余额；0 是「花完了」的真实余额，仍按余额账户呈现，不当成未配置。
            guard let amount = reading.numericValue, amount.isFinite, amount >= 0 else { return .unavailable }
            return .cashBalance
        }
        if reading.isCreditBalance { return .credits }
        if schedulableWindows(of: reading).isEmpty == false { return .percentWindow }
        // 未登记的账户：有百分比窗口按窗口，否则只能算不可比，绝不默认成 0% 已用。
        if reading.numericValue != nil, reading.currency.map({ $0 != "percent" }) == true,
           reading.percent == nil { return .cashBalance }
        return .unavailable
    }

    /// 豆包的活动赠送池与企业池是独立池子，不代表个人配额；
    /// 与 UsageAdvisor 保持同一口径，不进节奏判断和跨账户比较。
    static func schedulableWindows(of reading: BalanceReading) -> [BalanceWindowReading] {
        reading.windows.filter { window in
            window.id.hasPrefix("INC-") == false && window.id.hasPrefix("ENT-") == false
        }
    }

    /// 窗口真实长度：优先用来源给的分钟数，其次按标题里的「5 小时 / 近 7 天 / 每月」推断，
    /// 都推不出来时返回 nil（未知），由调用方明确显示「窗口长度未知」。
    static func windowLength(of window: BalanceWindowReading) -> TimeInterval? {
        if let minutes = window.durationMins, minutes > 0, Double(minutes).isFinite {
            return Double(minutes) * 60
        }
        let title = window.title
        let digits = Int(title.filter(\.isNumber))
        if title.contains("小时") || title.localizedCaseInsensitiveContains("hour") {
            let hours = digits ?? (title.contains("当前时段") ? 5 : 0)
            return (1...24).contains(hours) ? TimeInterval(hours) * 3_600 : nil
        }
        if title.contains("天") {
            let days = digits ?? 7
            return (1...31).contains(days) ? TimeInterval(days) * 86_400 : nil
        }
        if title.contains("周") { return 7 * 86_400 }
        if title.contains("月") { return 30 * 86_400 }
        return nil
    }

    /// 把一份新鲜读数换算成额度语义。百分比窗口带各自窗口的预测；
    /// 余额账户按余额历史序列估可用天数，样本不足时明确给不可用原因。
    static func metric(for reading: BalanceReading, now: Date,
                       balanceSamples: [QuotaBalanceSample],
                       forecasts: [String: QuotaExhaustionForecast],
                       config: QuotaForecastConfig = .default) -> QuotaMetric {
        switch accountClass(for: reading) {
        case .unavailable:
            return .unavailable(availabilityReason(for: reading, now: now))
        case .credits:
            return .points(QuotaPointsEstimate(amount: reading.numericValue,
                                               valueText: reading.valueText ?? "—",
                                               cycleText: pointsCycleText(for: reading)))
        case .cashBalance:
            guard let amount = reading.numericValue, amount.isFinite, let currency = reading.currency else {
                return .unavailable(.noComparableQuota)
            }
            return .balance(QuotaForecastEngine.balanceRunway(samples: balanceSamples, amount: amount,
                                                              currency: currency, now: now, config: config))
        case .percentWindow:
            let windows = schedulableWindows(of: reading).compactMap { window -> QuotaWindowSample? in
                guard window.remainingPercent >= 0, window.remainingPercent <= 100 else { return nil }
                let used = Double(max(0, min(100, 100 - window.remainingPercent)))
                let key = QuotaForecastEngine.windowKey(provider: reading.id, window: window.id)
                return QuotaWindowSample(key: key,
                                         title: "\(reading.title) · \(window.title)",
                                         usedPercent: used,
                                         windowLength: windowLength(of: window),
                                         resetAt: window.resetAt,
                                         forecast: forecasts[key])
            }
            return windows.isEmpty ? .unavailable(.noComparableQuota) : .windows(windows)
        }
    }

    static func availabilityReason(for reading: BalanceReading, now: Date) -> QuotaForecastUnavailable {
        switch reading.state {
        case .loading: return .noSamples
        case .unconfigured: return .notConfigured
        case .failed: return .readFailed
        case .stale: return .staleReading
        case .ok: return isFreshEnough(reading, now: now) ? .noComparableQuota : .staleReading
        }
    }

    static func isFreshEnough(_ reading: BalanceReading, now: Date) -> Bool {
        reading.isFresh(at: now)
    }

    /// 积分账户只说明「这一池剩多少、到什么周期」，不换算成百分比余量。
    static func pointsCycleText(for reading: BalanceReading) -> String? {
        guard let end = reading.billingCycleEnd else { return nil }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = TimeZone(identifier: "Asia/Shanghai") ?? .current
        formatter.dateFormat = "yyyy-MM-dd"
        return "至 \(formatter.string(from: end))"
    }

    /// 消耗估算部分：advisor 与详情面板共用同一句，避免两处口径漂移。
    static func balanceBurnSuffix(_ estimate: QuotaBalanceEstimate) -> String {
        guard let dailyBurn = estimate.dailyBurn, let runwayDays = estimate.runwayDays else {
            let reason = estimate.unavailableReason?.title ?? "样本不足"
            return " · 消耗速度\(reason)，无法估算"
        }
        let days = runwayDays < 1 ? "不足 1" : String(format: "%.1f", runwayDays)
        return " · 日均消耗 \(String(format: "%.2f", dailyBurn))，约 \(days) 天"
    }

    /// 余额账户的展示文案：估不出来就写「无法估算」，不给百分比。
    static func balanceText(_ estimate: QuotaBalanceEstimate, formatted amountText: String? = nil) -> String {
        let prefix = estimate.currency == "CNY" ? "¥" : estimate.currency + " "
        let amount = amountText ?? String(format: "%.2f", estimate.amount)
        return "余额 \(prefix)\(amount)" + balanceBurnSuffix(estimate)
    }
}

extension BalanceReading {
    /// 已登记的平台按账户类型判断。新平台使用明确的积分单位，避免把现金或百分比当作积分。
    var isCreditBalance: Bool {
        if QuotaSemantics.cashBalanceIDs.contains(id) { return false }
        if QuotaSemantics.creditsIDs.contains(id) { return true }
        let creditUnits = ["credits", "points", "积分"]
        if let currency, !currency.isEmpty { return creditUnits.contains(currency.lowercased()) }
        guard unitPrefix?.isEmpty != false, let unitSuffix else { return false }
        return creditUnits.contains(unitSuffix.trimmingCharacters(in: .whitespacesAndNewlines).lowercased())
    }

    var balanceAlert: CreditAlert? {
        if id == "deepseek" {
            guard currency?.uppercased() == "CNY" || (currency == nil && unitPrefix == "¥") else { return nil }
            return CreditAlert(below: 10)
        }
        return isCreditBalance ? CreditAlert.account(id) : nil
    }

    var hasLowCredits: Bool {
        isCreditBalance && isFresh() && (balanceAlert?.isLow(numericValue) ?? (numericValue == 0))
    }

    var hasLowBalance: Bool {
        guard case .ok = state else { return false }
        if isCreditBalance { return hasLowCredits }
        if id == "deepseek" { return isFresh() && balanceAlert?.isLow(numericValue) == true }
        return CreditAlert.lowPercent(percent)
    }

    var balanceAlertHelp: String? {
        guard isFresh(), let alert = balanceAlert else { return nil }
        if id == "deepseek" { return "人民币余额低于 ¥10 标红" }
        return alert.estimateText(numericValue)
    }
}
