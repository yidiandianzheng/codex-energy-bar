import Foundation

/// A Tibo-commitment probability published by codex-reset.com. Unlike the
/// cadence model, it is tied to a committed window and is the number the
/// source website shows as its headline.
struct ResetCommitmentSignal {
    let percent: Double
    let target: Date?
    let windowLabel: String?
    let announcedAt: Date?
    let signalType: String?
}

struct ResetRadarSnapshot {
    var primary: ResetRadarSources.Primary?
    var archive: ResetRadarSources.Archive?
    var reference: ResetReferenceForecast?
    var checkedAt: Date
    var errors: [String]
    var ag = AntigravityStatus()

    struct AntigravityStatus {
        static let url = URL(string: "https://aireset.info/en/")!
        var forecast: AntigravityResetForecast?
        var checkedAt: Date?
        var problem: String?

        func current(_ now: Date) -> AntigravityResetForecast? {
            guard forecast?.isFresh(now: now) == true else { return nil }
            return forecast
        }

        static func percent(_ value: Double?) -> String {
            guard let value else { return "—" }
            return value.formatted(.number.precision(.fractionLength(0...2))) + "%"
        }

        func label(_ now: Date, alertsOnly: Bool = false) -> String? {
            guard let f = current(now) else { return nil }
            let high = f.alertPercent(now: now)
            if alertsOnly && high == nil { return nil }
            guard let value = high ?? f.percent24 ?? f.percent48 else { return nil }
            let hours = value == f.percent24 ? 24 : 48
            return "\(hours)h " + Self.percent(value)
        }
    }

    func alertRows(now: Date) -> [String] {
        [alertPercentText(now: now).map { "C " + $0 },
         ag.label(now, alertsOnly: true).map { "反 " + $0 }].compactMap { $0 }
    }

    func activeWatch(now: Date) -> ResetRadarSources.Primary.Watch? {
        guard primaryIsFresh(now: now), let watch = primary?.data.active_watch,
              let observed = ResetRadarSources.date(watch.observed_at), observed <= now.addingTimeInterval(300),
              let expiry = ResetRadarSources.date(watch.expires_at), expiry > now, expiry > observed else { return nil }
        if let latest = primary?.data.latest_reset, latest.reset_type == "regular",
           let completed = ResetRadarSources.date(latest.announced_at), completed >= observed { return nil }
        if referenceMetadataIsFresh(now: now), let completed = ResetRadarSources.date(reference?.last_reset_at),
           completed >= observed { return nil }
        return watch
    }

    func primaryIsFresh(now: Date) -> Bool {
        guard let generated = ResetRadarSources.date(primary?.meta.generated_at) else { return false }
        return now.timeIntervalSince(checkedAt) <= 1800 && now.timeIntervalSince(generated) <= 1800
            && generated <= now.addingTimeInterval(300)
    }

    func usesAnnouncementProbability(now: Date) -> Bool {
        guard primaryIsFresh(now: now), let value = activeWatch(now: now)?.reset_chance_percent else { return false }
        return value.isFinite && (0...100).contains(value)
    }

    func announcementProbability(now: Date) -> Double? {
        guard usesAnnouncementProbability(now: now), let value = activeWatch(now: now)?.reset_chance_percent else { return nil }
        return value
    }

    /// Third-party schedule metadata is a source announcement, never official
    /// confirmation or a probability. One validity rule gates all its UI.
    static let officialGraceInterval: TimeInterval = 2 * 3600

    /// 同一帖放行：仅当来源把「上一次完成」与「下一次预告」写成同一条帖子
    /// （id 非空且完全相同、时刻完全相同）时才成立；不做任何时间容差。
    /// 不同帖哪怕只晚 1 秒，或同 id 但时刻不同，都按后续完成撤回。
    static func samePost(completedID: String?, completedAt: Date,
                         announcedID: String?, announcedAt: Date) -> Bool {
        guard let completedID = completedID?.trimmingCharacters(in: .whitespacesAndNewlines),
              let announcedID = announcedID?.trimmingCharacters(in: .whitespacesAndNewlines),
              !completedID.isEmpty, completedID == announcedID else { return false }
        return completedAt == announcedAt
    }

    func officialConfirmation(now: Date) -> ResetRadarSources.Primary.Scheduled? {
        guard primaryIsFresh(now: now), let scheduled = primary?.data.scheduled_reset else { return nil }
        if let status = scheduled.status?.lowercased(), !["scheduled", "announced", "pending"].contains(status) {
            return nil
        }
        guard scheduled.reset_type == "regular",
              let announced = ResetRadarSources.date(scheduled.announced_at),
              announced <= now.addingTimeInterval(300),
              let target = ResetRadarSources.date(scheduled.scheduled_for),
              target > announced,
              now <= target.addingTimeInterval(Self.officialGraceInterval) else { return nil }
        // 同一条普通重置预告帖同时宣布上一轮完成与下一轮未来窗口时，id 与时刻都相同，
        // 这不是后续完成；没有明确未来时间或不是同帖，一律按原规则撤回。
        if let latest = primary?.data.latest_reset, latest.reset_type == "regular",
           let completed = ResetRadarSources.date(latest.announced_at),
           !Self.samePost(completedID: latest.id, completedAt: completed,
                          announcedID: scheduled.id, announcedAt: announced),
           completed >= announced { return nil }
        if referenceMetadataIsFresh(now: now), let completed = ResetRadarSources.date(reference?.last_reset_at),
           completed >= announced { return nil }
        return scheduled
    }

    func usesOfficialConfirmation(now: Date) -> Bool { officialConfirmation(now: now) != nil }

    /// 福利预测只认「额外发放可存储重置卡」的 banked 预告。它与公共额度重置
    /// 用同一套时效与撤回规则，但两边互不清除：常规最新重置不能撤下卡预告，
    /// 卡发放也不能撤下常规预告；未知类型一律不猜。
    func bankedConfirmation(now: Date) -> ResetRadarSources.Primary.Scheduled? {
        guard primaryIsFresh(now: now), let scheduled = primary?.data.scheduled_reset else { return nil }
        if let status = scheduled.status?.lowercased(), !["scheduled", "announced", "pending"].contains(status) {
            return nil
        }
        guard scheduled.reset_type == "banked",
              let announced = ResetRadarSources.date(scheduled.announced_at),
              announced <= now.addingTimeInterval(300),
              let target = ResetRadarSources.date(scheduled.scheduled_for),
              target > announced,
              now <= target.addingTimeInterval(Self.officialGraceInterval) else { return nil }
        // 同类发放完成即撤下；只看 banked，不把常规重置当成卡已发放。
        if let latest = primary?.data.latest_reset, latest.reset_type == "banked",
           let completed = ResetRadarSources.date(latest.announced_at), completed >= announced { return nil }
        return scheduled
    }

    func usesBankedConfirmation(now: Date) -> Bool { bankedConfirmation(now: now) != nil }

    /// 公开福利消息的统计口径：只用于说明「最近有没有消息」，
    /// 不推算个人到账概率，也不把消息数当成发放次数。
    struct BankedMessageStats: Equatable {
        var latest: Date?
        var count30d: Int
    }

    func bankedMessageStats(now: Date) -> BankedMessageStats {
        var seen: Set<String> = []
        var dates: [Date] = []
        for event in archive?.events ?? [] where event.reset_type == "banked" {
            let id = event.tweet_id.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !id.isEmpty, seen.insert(id).inserted,
                  let at = ResetRadarSources.date(event.announced_at), at <= now else { continue }
            dates.append(at)
        }
        // 归档缺失时退回主站最新一条 banked；它同样必须不是未来时间。
        if dates.isEmpty, let latest = primary?.data.latest_reset, latest.reset_type == "banked",
           let at = ResetRadarSources.date(latest.announced_at), at <= now {
            dates.append(at)
        }
        let cutoff = now.addingTimeInterval(-30 * 86_400)
        return BankedMessageStats(latest: dates.max(), count30d: dates.filter { $0 >= cutoff }.count)
    }

    /// 侧栏「重置预测 / 福利预测」两行的纯文本出口。视图只做排版，
    /// 事件类型、窗口、时间、来源与数据状态都在这里确定，便于固定时钟回归。
    struct RailForecast: Equatable {
        enum Kind: String {
            case publicReset = "重置预测"
            case bankedReward = "福利预测"
        }

        let kind: Kind
        /// 两行形态的右侧短值。
        let value: String
        /// 合成一行时用的最短值。
        let compactValue: String
        /// 悬停与辅助功能共用的完整说明。
        let detail: String
        /// 有效主预测原始值严格大于 80% 时为 true：视图用高对比醒目标记。
        var alert = false
        /// 红行里的短提示，例如「93% 08:00前」。
        var alertText: String? = nil
    }

    func publicResetRailForecast(now: Date) -> RailForecast {
        // 有有效概率时主显概率：同帖预告（即使已修复识别）只把时间写进说明，
        // 不能把 93% 承诺窗口顶成一行「预告」。
        if let probability = rawProbability(now: now) {
            let window = publicResetWindowLabel(now: now)
            let shown = Self.railPercent(probability)
            let jointHeadline = jointModel && usesReferenceProbability(now: now) && commitmentProbability(now: now) == nil
            var detail = [jointHeadline ? "全局重置或新增存储重置卡" : "公共额度重置预测", "窗口 \(window)", "\(shown)%",
                          "来源 \(probabilitySourceName(now: now))"]
            if !jointHeadline, let pace24 = referenceProbability(now: now) {
                detail.append("24h \(Self.railPercent(pace24))%（\(modelName)）")
            }
            if let pace48 = referenceProbability48h(now: now) {
                detail.append("48h \(Self.railPercent(pace48))%（\(modelName)）")
            }
            if let confidence = confidenceText(now: now) { detail.append(confidence) }
            if let signal = commitmentSignal(now: now), let target = signal.target {
                detail.append("承诺窗口至 \(Self.deadlineText(target, now: now))（北京时间）")
            }
            if let watch = activeWatch(now: now) {
                detail.append("来源窗口「\(watch.forecast_window)」")
            }
            if let scheduled = officialConfirmation(now: now),
               let target = ResetRadarSources.date(scheduled.scheduled_for) {
                detail.append("来源预告 \(Self.railTime(target))（北京时间）")
            }
            let sourceTime = jointHeadline ? reference?.modelUpdatedAt
                : (commitmentProbability(now: now) != nil || usesReferenceProbability(now: now) && !isAveraged(now: now)
                   ? reference?.updated_at : primary?.meta.generated_at)
            detail.append("来源更新 \(ResetRadarSources.beijing(ResetRadarSources.date(sourceTime)))（北京时间）")
            detail.append("数据检查 \(ResetRadarSources.beijing(checkedAt))（北京时间）")
            let currentAlert = alert(now: now)
            return RailForecast(kind: .publicReset,
                                value: "\(window) · \(shown)%",
                                compactValue: "\(shown)%",
                                detail: detail.joined(separator: " · "),
                                alert: currentAlert != nil,
                                alertText: currentAlert == nil ? nil : alertShortText(now: now))
        }
        if let scheduled = officialConfirmation(now: now),
           let target = ResetRadarSources.date(scheduled.scheduled_for) {
            let due = target <= now
            return RailForecast(
                kind: .publicReset,
                value: due ? "到点 · 待确认" : "预告 " + Self.railTime(target),
                compactValue: due ? "到点待确认" : "预告" + Self.railDay(target),
                detail: "公共额度重置预告 · \(Self.deadlineText(target, now: now))（北京时间）"
                    + " · 来源 Codex Resets · " + (due ? "已到点，等待账户确认" : "待确认")
                    + " · 实际到账以账户额度为准")
        }
        if let watch = activeWatch(now: now) {
            return RailForecast(
                kind: .publicReset,
                value: "观察中",
                compactValue: "观察中",
                detail: "公共重置观察 · 窗口「\(watch.forecast_window)」 · 预警截至 "
                    + "\(ResetRadarSources.beijing(ResetRadarSources.date(watch.expires_at)))（北京时间）"
                    + " · 来源 Codex Resets · 暂无有效概率")
        }
        if primaryIsFresh(now: now) {
            return RailForecast(
                kind: .publicReset,
                value: "暂无预测",
                compactValue: "暂无预测",
                detail: "公共额度重置 · 已同步，暂无有效预告或概率 · 来源 Codex Resets"
                    + " · 来源更新 \(ResetRadarSources.beijing(ResetRadarSources.date(primary?.meta.generated_at)))（北京时间）")
        }
        if primary != nil || reference != nil {
            return RailForecast(kind: .publicReset, value: "数据已过期", compactValue: "已过期",
                                detail: "公共额度重置 · 上次数据已超过 30 分钟，未用于当前预测"
                                    + " · 最后检查 \(ResetRadarSources.beijing(checkedAt))（北京时间）")
        }
        return RailForecast(kind: .publicReset,
                            value: errors.isEmpty ? "待同步" : "同步失败",
                            compactValue: errors.isEmpty ? "待同步" : "失败",
                            detail: errors.isEmpty ? "公共额度重置 · 等待首次同步"
                                : "公共额度重置 · 同步失败：" + errors.joined(separator: "；"))
    }

    func bankedRewardRailForecast(now: Date) -> RailForecast {
        if let scheduled = bankedConfirmation(now: now),
           let target = ResetRadarSources.date(scheduled.scheduled_for) {
            let due = target <= now
            return RailForecast(
                kind: .bankedReward,
                value: due ? "到点 · 待确认" : "预告 " + Self.railTime(target),
                compactValue: due ? "到点待确认" : "预告" + Self.railDay(target),
                detail: "重置卡福利预告 · \(ResetRadarSources.beijing(target))（北京时间）"
                    + " · 来源 Codex Resets · " + (due ? "已到点，等待确认" : "待确认")
                    + " · 仅为公开预告，不代表个人已到账")
        }
        let stats = bankedMessageStats(now: now)
        if primaryIsFresh(now: now) {
            var detail = ["重置卡福利", "暂无预告"]
            if let latest = stats.latest {
                let days = max(0, Int(now.timeIntervalSince(latest) / 86_400))
                detail.append("最近一次公开福利消息 \(ResetRadarSources.beijing(latest))（\(days) 天前）")
                detail.append("近 30 天 \(stats.count30d) 条不同消息")
            } else {
                detail.append("近 30 天暂无公开福利消息")
            }
            detail.append("来源 Codex Resets")
            detail.append("仅为公开消息，非个人到账；不推算个人概率，重置卡库存以账户实读为准")
            return RailForecast(kind: .bankedReward, value: "暂无预告", compactValue: "暂无预告",
                                detail: detail.joined(separator: " · "))
        }
        if primary != nil {
            return RailForecast(kind: .bankedReward, value: "数据已过期", compactValue: "已过期",
                                detail: "重置卡福利 · 上次数据已超过 30 分钟，未用于当前判断"
                                    + " · 最后检查 \(ResetRadarSources.beijing(checkedAt))（北京时间）")
        }
        return RailForecast(kind: .bankedReward,
                            value: errors.isEmpty ? "待同步" : "同步失败",
                            compactValue: errors.isEmpty ? "待同步" : "失败",
                            detail: errors.isEmpty ? "重置卡福利 · 等待首次同步"
                                : "重置卡福利 · 同步失败：" + errors.joined(separator: "；"))
    }

    /// 概率行只写来源真实窗口：承诺信号有自己的截止窗口，不套 24h。
    func publicResetWindowLabel(now: Date) -> String {
        if commitmentProbability(now: now) != nil { return "承诺" }
        if isAveraged(now: now) { return "双源24h" }
        if usesReferenceProbability(now: now) { return "24h" }
        if let watch = activeWatch(now: now) { return Self.hourWindowLabel(watch.forecast_window) }
        return "窗口"
    }

    private static func hourWindowLabel(_ text: String) -> String {
        let lower = text.lowercased()
        if let range = lower.range(of: #"[0-9]+\s*(?:h|hours?|小时)"#, options: .regularExpression) {
            let digits = String(lower[range].filter(\.isNumber))
            if let hours = Int(digits) { return "\(hours)h" }
        }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "窗口" : trimmed
    }

    private static func railPercent(_ value: Double) -> String {
        value == value.rounded() ? "\(Int(value))" : String(format: "%.1f", value)
    }

    private static let railTimeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.timeZone = TimeZone(identifier: "Asia/Shanghai")
        formatter.dateFormat = "M/d HH:mm"
        return formatter
    }()

    private static let railDayFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.timeZone = TimeZone(identifier: "Asia/Shanghai")
        formatter.dateFormat = "M/d"
        return formatter
    }()

    private static func railTime(_ date: Date) -> String { railTimeFormatter.string(from: date) }
    private static func railDay(_ date: Date) -> String { railDayFormatter.string(from: date) }

    private static let deadlineFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.timeZone = TimeZone(identifier: "Asia/Shanghai")
        formatter.dateFormat = "M月d日 HH:mm"
        return formatter
    }()

    private static let beijingCalendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Shanghai")!
        return calendar
    }()

    /// 北京时间日期 + 今天/明天/昨天。跨日按北京时间算，倒计时与文案因此随日期变化。
    static func deadlineText(_ date: Date, now: Date) -> String {
        let text = deadlineFormatter.string(from: date)
        let day = beijingCalendar.startOfDay(for: date)
        let today = beijingCalendar.startOfDay(for: now)
        let days = Int(day.timeIntervalSince(today) / 86_400)
        switch days {
        case 0: return text + "（今天）"
        case 1: return text + "（明天）"
        case -1: return text + "（昨天）"
        default: return text
        }
    }

    /// Compatibility entry point; a dated source announcement has no implied odds.
    func officialProbability(now: Date) -> Double? { nil }

    /// Timestamp and reset-cycle freshness of the codex-reset.com response.
    /// Each published number is validated separately so one unusable field does
    /// not discard another documented reading from the same fresh response.
    private func referenceTimestampsAreFresh(now: Date) -> Bool {
        guard let updated = ResetRadarSources.date(reference?.updated_at),
              let lastReset = ResetRadarSources.date(reference?.last_reset_at),
              now.timeIntervalSince(checkedAt) <= 1800, now.timeIntervalSince(updated) <= 1800,
              updated <= now.addingTimeInterval(300), lastReset <= updated.addingTimeInterval(300) else { return false }
        return true
    }

    // 历史节奏按上次重置分轮，新公告则另按帖子身份核对。
    func referenceMetadataIsFresh(now: Date) -> Bool {
        guard referenceTimestampsAreFresh(now: now),
              let lastReset = ResetRadarSources.date(reference?.last_reset_at) else { return false }
        // The sites record observation and announcement at different instants of one reset.
        if let latest = primary?.data.latest_reset, latest.reset_type == "regular",
           let completed = ResetRadarSources.date(latest.announced_at),
           completed.timeIntervalSince(lastReset) > 3600 { return false }
        return true
    }

    var jointModel: Bool { reference?.isJoint == true }
    var modelName: String { jointModel ? "综合历史基准" : "独立节奏模型" }

    // 承诺信号由原有逻辑校验，综合预测失效不能撤销真实预告。
    private func modelIsCurrent(now: Date) -> Bool {
        guard referenceMetadataIsFresh(now: now) else { return false }
        guard jointModel else { return true }
        guard let updated = ResetRadarSources.date(reference?.modelUpdatedAt),
              let last = ResetRadarSources.date(reference?.last_reset_at) else { return false }
        return (-300...1800).contains(now.timeIntervalSince(updated)) && updated >= last
    }

    func confidenceText(now: Date) -> String? {
        guard modelIsCurrent(now: now) else { return nil }
        switch reference?.modelConfidence {
        case "low": return "模型置信度低"
        case "medium": return "模型置信度中等"
        case "high": return "模型置信度高"
        default: return nil
        }
    }

    func referenceIsFresh(now: Date) -> Bool {
        guard modelIsCurrent(now: now),
              let value = reference?.modelOdds?.rounded_24h, value.isFinite, (0...100).contains(value) else { return false }
        return true
    }

    /// The source's own published 48-hour cadence value; only metadata gated so
    /// the 24-hour and 48-hour readings remain independent.
    func referenceProbability48h(now: Date) -> Double? {
        guard modelIsCurrent(now: now),
              let value = reference?.modelOdds?.rounded_48h, value.isFinite, (0...100).contains(value) else { return nil }
        return value
    }

    /// The source website headlines its published Tibo-commitment signal for the
    /// committed window. Use that documented value while it is fresh, in range,
    /// not superseded by a confirmed reset, and not long past its deadline.
    func commitmentSignal(now: Date) -> ResetCommitmentSignal? {
        guard referenceTimestampsAreFresh(now: now), let signal = reference?.official_signal,
              let value = signal.score?.value ?? reference?.probabilities?.signal_percent,
              value.isFinite, (0...100).contains(value) else { return nil }
        let announced = ResetRadarSources.date(signal.at)
        if let announced, announced > now.addingTimeInterval(300) { return nil }
        // 同一条新预告：两站的帖子编号、发布时间均须一致。只用经校验的预告补全缺失时间。
        var matchingDeadline: Date?
        if let announced, primaryIsFresh(now: now), let schedule = primary?.data.scheduled_reset,
           let published = ResetRadarSources.date(schedule.announced_at),
           Self.samePost(completedID: schedule.id, completedAt: published,
                         announcedID: signal.tweet_id, announcedAt: announced) {
            guard let valid = officialConfirmation(now: now),
                  let time = ResetRadarSources.date(valid.scheduled_for) else { return nil }
            matchingDeadline = time
        }
        if !referenceMetadataIsFresh(now: now) {
            guard matchingDeadline != nil, let announced,
                  let updated = ResetRadarSources.date(reference?.updated_at), updated >= announced else { return nil }
        }
        let target = ResetRadarSources.date(signal.window?.target_at)
            ?? ResetRadarSources.date(signal.window?.end_at) ?? matchingDeadline
        if let target {
            if let announced, target <= announced { return nil }
            guard now <= target.addingTimeInterval(Self.officialGraceInterval) else { return nil }
        }
        if let announced {
            // 同一条帖子（id 与时刻都相同）且带明确未来窗口时，不是「承诺已被后续重置兑现」。
            var samePost = false
            if let target, let latest = primary?.data.latest_reset, latest.reset_type == "regular",
               let completed = ResetRadarSources.date(latest.announced_at) {
                samePost = target > announced
                    && Self.samePost(completedID: latest.id, completedAt: completed,
                                     announcedID: signal.tweet_id, announcedAt: announced)
            }
            if let latest = primary?.data.latest_reset, latest.reset_type == "regular",
               let completed = ResetRadarSources.date(latest.announced_at),
               !samePost, completed >= announced { return nil }
            if let lastReset = ResetRadarSources.date(reference?.last_reset_at), lastReset >= announced { return nil }
        }
        return ResetCommitmentSignal(percent: value, target: target, windowLabel: signal.window?.label,
                                     announcedAt: announced, signalType: signal.signal_type)
    }

    func commitmentProbability(now: Date) -> Double? { commitmentSignal(now: now)?.percent }

    /// Localized description of the committed window, for the detail page.
    func commitmentWindowDescription(now: Date) -> String? {
        guard let signal = commitmentSignal(now: now) else { return nil }
        if let target = signal.target { return "北京时间 " + Self.deadlineText(target, now: now) + "前" }
        if let label = signal.windowLabel?.trimmingCharacters(in: .whitespacesAndNewlines), !label.isEmpty {
            return "来源窗口「\(label)」"
        }
        return "来源未给出截止时间"
    }

    /// 来源发布的历史常见时段（本轮样例 UTC 20–23）。换算成北京时间并限定到
    /// 来源更新日，只当历史参考，不当作确定重置时刻或倒计时起点。
    func referenceTimeWindowText(now: Date) -> String? {
        guard modelIsCurrent(now: now), let window = reference?.modelWindow,
              let startHour = window.start_hour, let endHour = window.end_hour,
              (0...23).contains(startHour), (0...23).contains(endHour), endHour > startHour,
              let updated = ResetRadarSources.date(reference?.modelUpdatedAt),
              let zone = TimeZone(identifier: window.timezone ?? "UTC") else { return nil }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        let day = calendar.dateComponents([.year, .month, .day], from: updated)
        guard let start = calendar.date(from: DateComponents(year: day.year, month: day.month,
                                                             day: day.day, hour: startHour)),
              let end = calendar.date(from: DateComponents(year: day.year, month: day.month,
                                                           day: day.day, hour: endHour)) else { return nil }
        if jointModel {
            return "\(Self.hourMinuteFormatter.string(from: start))–\(Self.hourMinuteFormatter.string(from: end))（北京时间）"
        }
        return "北京时间 \(Self.rangeText(start, end))"
            + "（由来源 \(window.timezone ?? "UTC") \(startHour)–\(endHour) 时换算，仅历史参考，非确定重置时刻）"
    }

    private static let hourMinuteFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.timeZone = TimeZone(identifier: "Asia/Shanghai")
        formatter.dateFormat = "HH:mm"
        return formatter
    }()

    /// 北京时间的时段文本：同一天省略重复日期，跨日两边都写日期。
    private static func rangeText(_ start: Date, _ end: Date) -> String {
        let startText = deadlineFormatter.string(from: start)
        let endDay = beijingCalendar.startOfDay(for: end)
        if beijingCalendar.startOfDay(for: start) == endDay {
            return startText + "–" + hourMinuteFormatter.string(from: end)
        }
        return startText + "–" + deadlineFormatter.string(from: end)
    }

    /// What the source website itself displays as its headline probability.
    func referenceHeadlineProbability(now: Date) -> Double? {
        commitmentProbability(now: now) ?? referenceProbability(now: now)
    }

    func referenceProbability(now: Date) -> Double? {
        referenceIsFresh(now: now) ? reference?.modelOdds?.rounded_24h : nil
    }

    func announcementIs24h(now: Date) -> Bool {
        guard let watch = activeWatch(now: now) else { return false }
        let window = watch.forecast_window.lowercased().replacingOccurrences(of: "_", with: " ")
        return window.range(of: #"(?<![0-9])24\s*(?:h(?:ours?)?|小时)(?![a-z0-9])"#,
                            options: .regularExpression) != nil
            && window.range(of: #"(?<![0-9])48\s*(?:h(?:ours?)?|小时)"#,
                            options: .regularExpression) == nil
    }

    func isAveraged(now: Date) -> Bool {
        !jointModel && commitmentProbability(now: now) == nil
            && announcementProbability(now: now) != nil
            && referenceProbability(now: now) != nil
            && announcementIs24h(now: now)
    }

    func usesReferenceProbability(now: Date) -> Bool {
        commitmentProbability(now: now) != nil
            || (referenceProbability(now: now) != nil
                && (announcementProbability(now: now) == nil || isAveraged(now: now)))
    }

    func rawProbability(now: Date) -> Double? {
        // The source's committed-window signal is its displayed headline and
        // describes a different question than the rolling 24h cadence model.
        if let committed = commitmentProbability(now: now) { return committed }
        let primaryValue = announcementProbability(now: now)
        let referenceValue = referenceProbability(now: now)
        if isAveraged(now: now), let primaryValue, let referenceValue { return (primaryValue + referenceValue) / 2 }
        return primaryValue ?? referenceValue
    }

    func probability(now: Date) -> Int? { rawProbability(now: now).map { Int($0.rounded()) } }

    func forecastIsFresh(now: Date) -> Bool { probability(now: now) != nil }

    func probabilitySourceName(now: Date) -> String {
        if commitmentProbability(now: now) != nil { return "codex-reset.com" }
        if isAveraged(now: now) { return "双源平均" }
        return usesReferenceProbability(now: now) ? "codex-reset.com" : "Codex Resets"
    }

    func probabilitySourceURL(now: Date) -> URL? {
        if commitmentProbability(now: now) != nil { return ResetReferenceForecast.pageURL }
        if isAveraged(now: now) { return nil }
        return usesReferenceProbability(now: now) ? ResetReferenceForecast.pageURL : ResetRadarSources.primaryURL
    }

    func compactForecastDetail(now: Date) -> String {
        if let schedule = compactScheduleText(now: now) { return schedule }
        if let target = commitmentSignal(now: now)?.target {
            let formatter = DateFormatter()
            formatter.timeZone = TimeZone(identifier: "Asia/Shanghai")
            formatter.locale = Locale(identifier: "zh_CN")
            formatter.dateFormat = "M/d HH:mm"
            return "承诺至 " + formatter.string(from: target)
        }
        if isAveraged(now: now) { return "双源平均" }
        if usesReferenceProbability(now: now) { return "codex-reset.com" }
        if let watch = activeWatch(now: now), let expiry = ResetRadarSources.date(watch.expires_at) {
            let formatter = DateFormatter()
            formatter.timeZone = TimeZone(identifier: "Asia/Shanghai")
            formatter.locale = Locale(identifier: "zh_CN")
            formatter.dateFormat = "M/d HH:mm"
            return "观察至" + formatter.string(from: expiry)
        }
        return "查看依据"
    }

    func probabilityTitle(now: Date) -> String {
        if commitmentProbability(now: now) != nil { return "承诺预测" }
        if isAveraged(now: now) { return "24h参考" }
        if usesReferenceProbability(now: now) { return jointModel ? "24 小时综合预测" : "24h预测" }
        guard activeWatch(now: now) != nil else { return "重置预警" }
        return announcementIs24h(now: now) ? "24h预警" : "来源预警"
    }

    func scheduleText(now: Date) -> String? {
        guard let scheduled = officialConfirmation(now: now),
              let time = ResetRadarSources.date(scheduled.scheduled_for) else { return nil }
        return (time < now ? "来源预告已到，待确认：" : "来源预告：") + Self.deadlineText(time, now: now)
    }

    /// Countdown tracks the third-party source's dated announcement; when that
    /// metadata is missing, the source's committed window is still a dated
    /// promise and keeps its own countdown. Completed, withdrawn, invalid or
    /// stale metadata removes it everywhere.
    func countdownTarget(now: Date) -> Date? {
        if let scheduled = officialConfirmation(now: now) {
            return ResetRadarSources.date(scheduled.scheduled_for)
        }
        return commitmentSignal(now: now)?.target
    }

    /// 倒计时的来源口径：来源预告 / 承诺窗口。两者都不等于确定到账。
    func countdownLabel(now: Date) -> String {
        officialConfirmation(now: now) != nil ? "来源预告倒计时" : "承诺窗口倒计时"
    }

    func countdownText(now: Date) -> String? {
        guard let value = countdownValue(now: now), let target = countdownTarget(now: now) else { return nil }
        return target > now ? countdownLabel(now: now) + " " + value : value
    }

    func countdownValue(now: Date) -> String? {
        guard let target = countdownTarget(now: now) else { return nil }
        return Self.remainingTime(until: target, now: now)
    }

    static func remainingTime(until target: Date, now: Date) -> String {
        let remaining = target.timeIntervalSince(now)
        guard remaining > 0 else { return "时间已到·待确认" }
        let seconds = Int(ceil(remaining))
        let days = seconds / 86400
        let clock = String(format: "%02d:%02d:%02d", seconds / 3600 % 24, seconds / 60 % 60, seconds % 60)
        return (days > 0 ? "\(days)天 " : "") + clock
    }

    /// 醒目提醒：只有「有效主预测原始值严格大于 80%」才成立。承诺窗口到点即停止
    /// 提醒，避免把预告当成确定到账；Mini 横条、侧栏、76 pt 超 Mini 与详情共用。
    struct ResetAlert: Equatable {
        let percent: Double
        let target: Date?
    }

    func alert(now: Date) -> ResetAlert? {
        guard let raw = rawProbability(now: now), raw.isFinite, raw > 80 else { return nil }
        let signal = commitmentSignal(now: now)
        if let target = signal?.target, now >= target { return nil }
        return ResetAlert(percent: raw, target: signal?.target)
    }

    /// 侧栏红行短提示：例如「93% 08:00前」；跨日时带日期「93% 12/27 08:00前」。
    func alertShortText(now: Date) -> String? {
        guard let current = alert(now: now) else { return nil }
        let value = current.percent
        let shown = (value == value.rounded() ? "\(Int(value))" : String(format: "%.1f", value)) + "%"
        guard let target = current.target else { return shown }
        let time = Self.beijingCalendar.isDate(target, inSameDayAs: now)
            ? Self.hourMinuteFormatter.string(from: target)
            : Self.railTime(target)
        return shown + " " + time + "前"
    }

    /// 与主数字同一份原始值，四舍五入只用于显示，不做阈值判断。
    func alertPercentText(now: Date) -> String? {
        guard let alert = alert(now: now) else { return nil }
        let value = alert.percent
        return (value == value.rounded() ? "\(Int(value))" : String(format: "%.1f", value)) + "%"
    }

    /// 窄条里的一行窗口：只写「至 M/d HH:mm 前」，完整口径留在详情与悬停说明。
    func alertWindowText(now: Date) -> String? {
        guard let alert = alert(now: now) else { return nil }
        guard let target = alert.target else { return compactForecastDetail(now: now) }
        return Self.railTime(target) + " 前"
    }

    func compactScheduleText(now: Date) -> String? {
        guard let scheduled = officialConfirmation(now: now),
              let date = ResetRadarSources.date(scheduled.scheduled_for) else { return nil }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.timeZone = TimeZone(identifier: "Asia/Shanghai")
        formatter.dateFormat = "M/d HH:mm"
        return "来源预告 " + formatter.string(from: date)
    }

    func compactText(now: Date) -> String {
        if let probability = probability(now: now) {
            let window = compactForecastDetail(now: now)
            return "\(probabilityTitle(now: now)) \(probability)% · \(window)" + (countdownText(now: now).map { " · \($0)" } ?? "")
        }
        if primaryIsFresh(now: now) {
            if let schedule = compactScheduleText(now: now) { return "重置预告 · " + schedule }
            if activeWatch(now: now) != nil { return "重置观察 · " + compactForecastDetail(now: now) }
            return archive == nil && !errors.isEmpty ? "暂无预警 · 消息待同步" : "重置雷达 · 暂无预警"
        }
        if archive != nil && !errors.isEmpty { return "消息已更新 · 预警待同步" }
        if primary != nil || reference != nil { return "重置雷达 · 数据已过期" }
        return errors.isEmpty ? "重置雷达 · 等待同步" : "重置雷达 · 同步失败"
    }
}
