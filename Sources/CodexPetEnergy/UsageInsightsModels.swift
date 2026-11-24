import Foundation

/// 趋势页与「使用建议」共用的只读快照。
/// 单独成文件，让离线回归脚本只编译数据模型，不必拉进整个控制器与项目用量解析链。
struct UsageInsightsSnapshot: Equatable {
    let generatedAt: Date
    let archive: UsageHistoryArchive
    /// key = "账户 id:窗口 id"
    let forecasts: [String: QuotaExhaustionForecast]
    let pace: [String: QuotaPaceVerdict]
    let alerts: [QuotaAlertEvent]
    let headroom: QuotaHeadroomAdvice?
    /// 触发调度判断的最受限窗口。只有长窗口才允许建议换账户；
    /// 短窗口（5 小时这类）只用于「等本窗口重置」提示。
    let constraint: QuotaWindowConstraint?
    /// 每个新鲜账户的额度语义（窗口 / 余额 / 积分 / 不可用）。
    let metrics: [String: QuotaMetric]
    let windowTitles: [String: String]
    let accountTitles: [String: String]

    static let empty = UsageInsightsSnapshot(generatedAt: .distantPast, archive: .empty,
                                            forecasts: [:], pace: [:], alerts: [],
                                            headroom: nil, constraint: nil, metrics: [:],
                                            windowTitles: [:], accountTitles: [:])

    var dayCount: Int { archive.days.count }
    var beforeResetCount: Int { forecasts.values.filter(\.isBeforeReset).count }
    var recentDays: [UsageHistoryDay] { UsageHistoryStore.series(archive, days: 30, now: generatedAt) }
    var todayTokens: Int { archive.days[UsageHistoryStore.dayKey(generatedAt)]?.totalTokens ?? 0 }
    func title(for windowKey: String) -> String { windowTitles[windowKey] ?? windowKey }
    func accountTitle(for provider: String) -> String { accountTitles[provider] ?? provider }
    func windowLength(for windowKey: String) -> TimeInterval? {
        for metric in metrics.values {
            if let match = metric.windows.first(where: { $0.key == windowKey }) { return match.windowLength }
        }
        return nil
    }
    /// 短窗口耗尽的可读提示：只在没有换账户建议、且确实有一个短窗口越线时给。
    var windowWaitHint: QuotaWindowConstraint? {
        guard headroom == nil, let constraint, !constraint.allowsCrossAccountSwitch else { return nil }
        return constraint
    }
}
