import SwiftUI

/// 总览页顶部的「视频算力」卡片。与编程账户表完全分开：
/// LibTV 读官方积分与 5 秒样本试算折算分钟数，小云雀读官方只读积分与每秒价目。
/// 不进入 BalanceProvider、换号建议或 Mini 紧凑栏布局。
///
/// 倒计时由本卡片自己的每秒 `TimelineView` 驱动：不依赖顶部刷新频率，
/// 不改动 `EnergyStore.clockTimer`，也不会因为走秒而触发任何接口请求。
struct VideoComputeCard: View {
    let snapshot: VideoComputeSnapshot
    let isLoading: Bool

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            card(now: context.date)
        }
    }

    private func card(now: Date) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text("视频算力").font(EnergyTypography.Detail.section)
                Spacer(minLength: 8)
                Text(isLoading ? "刷新中…" : "刷新随顶部")
                    .font(EnergyTypography.Detail.caption)
                    .foregroundStyle(.tertiary)
            }

            if let libtv = snapshot.libtv {
                platformSection(libtv, now: now)
            }
            if let xiaoyunque = snapshot.xiaoyunque {
                Divider().overlay(EnergyVisualStyle.hairline)
                platformSection(xiaoyunque, now: now)
            }
        }
        .padding(EnergyVisualStyle.cardInset)
        .energyCardSurface()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("视频算力")
        .accessibilityValue(accessibilitySummary(now: now))
    }

    // MARK: - 单个平台

    private func platformSection(_ platform: VideoPlatformReading, now: Date) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(platform.title).font(EnergyTypography.Detail.label)
                if let plan = platform.plan {
                    Text(plan)
                        .font(EnergyTypography.Detail.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1)
                        .overlay(Capsule().strokeBorder(EnergyVisualStyle.statusChipStroke, lineWidth: 0.5))
                }
                Spacer(minLength: 6)
                Text(platform.showsData ? platform.pointsText : "—")
                    .font(EnergyTypography.Detail.rowValue)
                    .lineLimit(1)
                Text("积分").font(EnergyTypography.Detail.caption).foregroundStyle(.secondary)
            }

            // 到期 / 更新两行倒计时：秒级走字，红色只留给 24 小时内与已过期。
            ForEach(timelineLines(platform, now: now), id: \.self) { line in
                Text(line.text)
                    .font(EnergyTypography.Detail.caption)
                    .foregroundStyle(line.tint)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if !platform.state.isUsable, let stateMessage = platform.state.message {
                Text(stateMessage)
                    .font(EnergyTypography.Detail.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            ForEach(platform.quotes) { quote in
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(quote.title)
                        .font(EnergyTypography.Detail.body)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 6)
                    Text(quote.hasRate ? quote.rateText : "—")
                        .font(EnergyTypography.Detail.caption)
                        .foregroundStyle(.secondary)
                        .frame(width: 52, alignment: .trailing)
                    Text(quoteRowValue(quote))
                        .font(EnergyTypography.Detail.label)
                        .lineLimit(2)
                        .multilineTextAlignment(.trailing)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(width: 112, alignment: .trailing)
                }
            }

            if let note = platform.note {
                Text(note)
                    .font(EnergyTypography.Detail.caption)
                    .foregroundStyle(.tertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func quoteRowValue(_ quote: VideoModelQuote) -> String {
        quote.hasRate ? "约 \(quote.minutesText) 分钟" : (quote.failureText ?? "读取失败")
    }

    // MARK: - 倒计时行

    private struct TimelineLine: Hashable {
        let text: String
        let tint: Color
    }

    /// 一个平台最多两行：LibTV 是「积分到期」+「额度更新」（官方值），
    /// 小云雀只有「预计更新」（按近两月发放推断）。旧数据行统一用次要色，不再强调紧急。
    private func timelineLines(_ platform: VideoPlatformReading, now: Date) -> [TimelineLine] {
        var lines: [TimelineLine] = []
        let shows = platform.showsData
        let balance = platform.balance

        if let expiresAt = balance?.expiresAt, shows {
            let countdown = VideoComputeText.countdown(to: expiresAt, now: now)
            let tint: Color
            if case .stale = platform.state {
                tint = .secondary
            } else {
                tint = VideoComputeText.expiryIsUrgent(expiresAt, now: now)
                    ? EnergyVisualStyle.expiryUrgent : EnergyVisualStyle.expiryApproaching
            }
            lines.append(TimelineLine(text: "积分到期 \(VideoComputeText.dateTime(expiresAt)) · \(countdown)",
                                      tint: tint))
        }

        if let nextUpdateAt = balance?.nextUpdateAt, shows {
            let estimated = balance?.updateIsEstimated == true
            let prefix = estimated ? "预计更新" : "额度更新"
            let suffix = estimated ? " · 按近两月发放推断" : ""
            let countdown = VideoComputeText.countdown(to: nextUpdateAt, now: now)
            let tint: Color
            if case .stale = platform.state {
                tint = .secondary
            } else {
                tint = VideoComputeText.expiryIsUrgent(nextUpdateAt, now: now)
                    ? EnergyVisualStyle.expiryUrgent : EnergyVisualStyle.expiryApproaching
            }
            lines.append(TimelineLine(text: "\(prefix) \(VideoComputeText.dateTime(nextUpdateAt)) · \(countdown)\(suffix)",
                                      tint: tint))
        } else if platform.kind == .xiaoyunque, shows {
            lines.append(TimelineLine(text: VideoComputeText.update(nil), tint: .secondary))
        }
        return lines
    }

    // MARK: - 无障碍摘要

    private func accessibilitySummary(now: Date) -> String {
        var parts: [String] = []
        for platform in snapshot.platforms {
            if platform.showsData {
                parts.append("\(platform.title) \(platform.pointsText) 积分")
                if let expiresAt = platform.balance?.expiresAt {
                    parts.append("积分到期 \(VideoComputeText.dateTime(expiresAt))，"
                        + VideoComputeText.countdown(to: expiresAt, now: now))
                }
                if let nextUpdateAt = platform.balance?.nextUpdateAt {
                    let prefix = platform.balance?.updateIsEstimated == true ? "预计更新" : "额度更新"
                    parts.append("\(prefix) \(VideoComputeText.dateTime(nextUpdateAt))，"
                        + VideoComputeText.countdown(to: nextUpdateAt, now: now))
                } else if platform.kind == .xiaoyunque {
                    parts.append(VideoComputeText.update(nil))
                }
                for quote in platform.quotes where quote.hasRate {
                    parts.append("\(quote.title) 约 \(quote.minutesText) 分钟")
                }
            } else {
                parts.append("\(platform.title) \(platform.state.message ?? "读取中")")
            }
        }
        return parts.joined(separator: "；")
    }
}
