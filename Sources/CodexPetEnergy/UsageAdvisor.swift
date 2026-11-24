import Foundation

enum UsageLevel: Equatable {
    case ample, tight, critical, unknown, unavailable
    var title: String {
        switch self {
        case .ample: "充裕"
        case .tight: "偏紧"
        case .critical: "告急"
        case .unknown: "未定额"
        case .unavailable: "不可用"
        }
    }
    var isWarning: Bool { self == .critical || self == .tight }
}
struct UsageAdvice: Equatable {
    let recommendedID: String?
    let headline: String
    let detail: String
    let compactText: String
    let levels: [String: UsageLevel]
    static let unavailable = UsageAdvice(recommendedID: nil, headline: "暂无可用建议",
        detail: "等待新鲜且可用的账户读数。", compactText: "暂无可用建议", levels: [:])
    func level(for id: String) -> UsageLevel { levels[id] ?? .unavailable }
}

enum AIUsageAdvisor {
    private struct Candidate {
        let id: String
        let title: String
        let level: UsageLevel
        let score: Double
        /// Full sentence, including the recovery time.
        let reason: String
        /// One-line version for the Mini strip: recovery time stays in `detail`.
        let compactReason: String
    }
    /// 旧口径：静态阈值 + 写死的偏好加分。离线回归与布局快照继续走这里。
    static func advise(readings: [BalanceReading], now: Date = .now) -> UsageAdvice {
        advise(readings: readings, now: now, adjustments: [:])
    }

    /// 竞品模式：把「喜好」从手工常量换成耗尽预测与跨账户余量的动态分。
    /// 尚未积累时序数据时自动退回旧规则，避免首启就给出无依据的建议。
    static func advise(readings: [BalanceReading], now: Date = .now,
                       insights: UsageInsightsSnapshot) -> UsageAdvice {
        guard insights.generatedAt != .distantPast else { return advise(readings: readings, now: now) }
        var adjustments: [String: Double] = [:]
        // 先抵消旧的主观偏好，再叠加数据驱动的加减分。
        for reading in readings {
            adjustments[reading.id, default: 0] -= staticPreference(for: reading.id)
        }
        for (key, forecast) in insights.forecasts {
            let provider = key.split(separator: ":", maxSplits: 1).first.map(String.init) ?? key
            switch forecast {
            case .beforeReset: adjustments[provider, default: 0] -= 25
            case .afterReset: adjustments[provider, default: 0] += 8
            case .unknown: break
            }
        }
        if let headroom = insights.headroom {
            adjustments[headroom.alternativeProvider, default: 0] += 35
            adjustments[headroom.constrainedProvider, default: 0] -= 10
        }
        let base = advise(readings: readings, now: now, adjustments: adjustments,
                          metrics: insights.metrics)
        // 跨账户建议只认百分比窗口，而且必须和 levels 一致：
        // 备选账户自身偏紧 / 告急 / 未定额时，绝不输出「建议改用 X」。
        if let headroom = insights.headroom,
           base.level(for: headroom.alternativeProvider) == .ample {
            let alternative = insights.accountTitle(for: headroom.alternativeProvider)
            let constrained = insights.accountTitle(for: headroom.constrainedProvider)
            let advantage = Int((headroom.alternativeRemaining - headroom.constrainedRemaining).rounded())
            let detail = "\(constrained)剩 \(Int(headroom.constrainedRemaining.rounded()))%，"
                + "\(alternative)还有 \(Int(headroom.alternativeRemaining.rounded()))%（多 \(advantage) 个百分点）"
            return UsageAdvice(recommendedID: headroom.alternativeProvider,
                               headline: "建议改用\(alternative)", detail: detail,
                               compactText: "建议改用\(alternative) · 余量多 \(advantage) 点",
                               levels: base.levels)
        }
        if let note = runwayNote(insights: insights, base: base, now: now) {
            return UsageAdvice(recommendedID: base.recommendedID, headline: base.headline,
                               detail: base.detail + "；" + note, compactText: base.compactText,
                               levels: base.levels)
        }
        return base
    }

    /// 趋势页首页都要用到的两句补充：
    /// 1）某个窗口按当前速度会在重置前耗尽；
    /// 2）只有 5 小时这类短窗口耗尽时，说「等本窗口重置」而不是换账户。
    private static func runwayNote(insights: UsageInsightsSnapshot, base: UsageAdvice,
                                   now: Date) -> String? {
        if let wait = insights.windowWaitHint {
            let remaining = Int(wait.remainingPercent.rounded())
            let clock = wait.resetAt.map { "\(timeText($0, now: now)) 重置" } ?? "重置时间未知"
            return "\(wait.windowTitle)剩 \(remaining)%，等\(clock)即可，不必换账户"
        }
        if let headroom = insights.headroom {
            let alternative = insights.accountTitle(for: headroom.alternativeProvider)
            return "\(insights.accountTitle(for: headroom.constrainedProvider))的周额度偏紧，"
                + "\(alternative)当前不是充裕状态，先按原计划使用"
        }
        guard let entry = insights.forecasts.first(where: { $0.value.isBeforeReset }),
              case .beforeReset(let exhaustAt, let resetAt, _) = entry.value else { return nil }
        return "\(insights.title(for: entry.key))：按当前速度约 \(timeText(exhaustAt, now: now)) 耗尽，"
            + "早于 \(timeText(resetAt, now: now)) 重置"
    }

    private static func timeText(_ date: Date, now: Date) -> String {
        let formatter = DateFormatter()
        formatter.timeZone = TimeZone(identifier: "Asia/Shanghai") ?? .current
        let sameDay = Calendar(identifier: .gregorian).isDate(date, inSameDayAs: now)
        formatter.dateFormat = sameDay ? "HH:mm" : "MM-dd HH:mm"
        return formatter.string(from: date)
    }

    private static func staticPreference(for id: String) -> Double {
        id == "doubao" ? 12 : id == "codex" ? 8 : 4
    }

    private static func advise(readings: [BalanceReading], now: Date,
                               adjustments: [String: Double],
                               metrics: [String: QuotaMetric] = [:]) -> UsageAdvice {
        var levels: [String: UsageLevel] = [:]
        var candidates: [Candidate] = []
        for reading in readings {
            let candidate = candidate(for: reading, now: now,
                                      scoreAdjustment: adjustments[reading.id] ?? 0,
                                      metric: metrics[reading.id])
            levels[reading.id] = candidate?.level ?? .unavailable
            if let candidate { candidates.append(candidate) }
        }
        // 积分账户没有可跨账户比较的配额分母，只作为余额展示；它们不进入推荐池。
        let ranked = candidates.filter { $0.level != .critical && $0.level != .unknown }
        let critical = candidates.filter { $0.level == .critical }
        let pool = ranked.isEmpty ? critical : ranked
        guard let best = pool.max(by: { $0.score < $1.score }) else {
            let detail = candidates.contains { $0.level == .unknown }
                ? "只有积分余额可读；积分账户不参与跨账户推荐，请查看账户状态。"
                : "账户额度耗尽、读取失败或数据已过期，请查看账户状态。"
            return UsageAdvice(recommendedID: nil, headline: "暂无可用建议", detail: detail, compactText: "暂无可用建议", levels: levels)
        }
        let headline = best.level == .critical ? "可用额度偏低" : "推荐\(best.title)"
        return UsageAdvice(recommendedID: best.id, headline: headline,
            detail: "\(best.title)：\(best.reason)", compactText: "\(headline) · \(best.compactReason)", levels: levels)
    }
    static func level(for reading: BalanceReading, now: Date = .now) -> UsageLevel {
        candidate(for: reading, now: now)?.level ?? .unavailable
    }
    private static func candidate(for reading: BalanceReading, now: Date,
                                   scoreAdjustment: Double = 0,
                                   metric: QuotaMetric? = nil) -> Candidate? {
        guard reading.isFresh(at: now) else { return nil }
        if reading.id == "deepseek" {
            guard let money = reading.numericValue, money.isFinite, money > 0, let currency = reading.currency else { return nil }
            // Different currencies are never compared using CNY thresholds.
            let isCNY = currency == "CNY"
            let level: UsageLevel = isCNY ? (money >= 30 ? .ample : money >= 10 ? .tight : .critical) : .tight
            // 现金余额没有百分比分母：只显示余额与消耗估算，绝不换算成「还剩 100%」。
            let balance = "余额 \(reading.unitPrefix ?? currency + " ")\(reading.valueText ?? "—")"
                + balanceRunwaySuffix(metric)
            return Candidate(id: reading.id, title: reading.title, level: level,
                score: isCNY ? min(20, money) : 10,
                reason: balance, compactReason: balance)
        }
        // 千问办公、Qoder CN 与 Trae CN 是积分余额：套餐百分比只说明"这一池用了多少"，
        // 不能当作可用余量横向比较（498/498 = 100% 并不代表额度充裕）。统一标为
        // 未定额，只展示余额；推荐池会跳过它们。
        if ["qwenwork", "qoder", "trae"].contains(reading.id) {
            guard let value = reading.valueText else { return nil }
            let balance = "积分 \(value)" + (pointsCycleSuffix(metric) ?? "")
            return Candidate(id: reading.id, title: reading.title, level: .unknown, score: 0,
                             reason: balance, compactReason: "积分 \(value)")
        }
        // Reward and enterprise pools are independent, not constraints on personal quota.
        let windows = reading.id == "doubao" ? reading.windows.filter { !$0.id.hasPrefix("INC-") && !$0.id.hasPrefix("ENT-") } : reading.windows
        if reading.id == "doubao", windows.isEmpty { return nil }
        let limiting = windows.min { $0.remainingPercent < $1.remainingPercent }
        guard let percent = limiting?.remainingPercent ?? reading.percent, percent > 0 else { return nil }
        // A reset timestamp passing does not prove that the account has recovered.
        let level: UsageLevel = percent >= 30 ? .ample : percent >= 10 ? .tight : .critical
        let preference = staticPreference(for: reading.id) + scoreAdjustment
        let label = limiting.map(compactWindowLabel)
            ?? (reading.id == "workbuddy" || reading.id == "workbuddyintl" || reading.id == "dumate"
                ? "积分" : "额度")
        let compactReason = "\(label)剩 \(percent)%"
        let reason = compactReason + resetText(limiting?.resetAt, now: now)
        return Candidate(id: reading.id, title: reading.title, level: level,
            score: Double(percent) + preference, reason: reason, compactReason: compactReason)
    }
    /// "账户 · 5小时" is useful in the account detail list but too long for the
    /// one-line recommendation strip; the window duration alone is enough there.
    private static func compactWindowLabel(_ window: BalanceWindowReading) -> String {
        let prefix = "账户 · "
        return window.title.hasPrefix(prefix) ? String(window.title.dropFirst(prefix.count)) : window.title
    }

    /// 余额账户的消耗估算补充：样本不足时明确「无法估算」，不换算成百分比余量。
    /// 文案与详情面板共用 QuotaSemantics，只返回「· …」这一段，前缀由调用方给。
    private static func balanceRunwaySuffix(_ metric: QuotaMetric?) -> String {
        guard case .balance(let estimate)? = metric else { return " · 消耗速度未知，无法估算" }
        return QuotaSemantics.balanceBurnSuffix(estimate)
    }

    private static func pointsCycleSuffix(_ metric: QuotaMetric?) -> String? {
        guard case .points(let points)? = metric, let cycle = points.cycleText else { return nil }
        return " · \(cycle)"
    }
    private static func resetText(_ reset: Date?, now: Date) -> String {
        guard let reset else { return "" }
        let interval = reset.timeIntervalSince(now)
        guard interval > 0 else { return "，恢复待确认" }
        if interval < 3600 { return "，约 \(max(1, Int(interval / 60))) 分钟后恢复" }
        if interval < 86400 { return "，约 \(Int(interval / 3600)) 小时后恢复" }
        return "，约 \(Int(interval / 86400)) 天后恢复"
    }
}
