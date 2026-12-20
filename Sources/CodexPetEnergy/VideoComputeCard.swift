import SwiftUI

/// 总览页顶部的「视频算力」卡片。与编程账户表完全分开：
/// LibTV 读官方积分与 5 秒样本试算折算分钟数，小云雀读官方只读积分与每秒价目，
/// 新片场 AIGC 读本机 Shotlab CLI 的创作币余额。
/// 不进入 BalanceProvider、换号建议或 Mini 紧凑栏布局。
///
/// 只在倒计时行走秒，报价、账户状态和静态日期随快照更新。
struct VideoComputeCard: View {
    let snapshot: VideoComputeSnapshot
    let refreshing: Set<VideoPlatformKind>
    let retry: (VideoPlatformKind) -> Void

    let openBudget: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text("视频算力").font(EnergyTypography.Detail.section)
                Spacer(minLength: 8)
                Button("预算试算", action: openBudget)
                    .controlSize(.small)
                    .accessibilityLabel("打开视频预算试算")
                if !refreshing.isEmpty {
                    Text("刷新中…")
                        .font(EnergyTypography.Detail.caption)
                        .foregroundStyle(.secondary)
                }
            }

            ForEach(snapshot.platforms) { platform in
                if platform.id != snapshot.platforms.first?.id {
                    Divider().overlay(EnergyVisualStyle.hairline)
                }
                platformSection(platform)
            }
        }
        .padding(EnergyVisualStyle.cardInset)
        .energyCardSurface()
        .accessibilityElement(children: .contain)
    }

    // MARK: - 单个平台

    private func platformSection(_ platform: VideoPlatformReading) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(platform.title)
                    .font(EnergyTypography.Detail.label)
                    .fixedSize()
                if let plan = platform.plan {
                    Text(plan)
                        .font(EnergyTypography.Detail.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1)
                        .overlay(Capsule().strokeBorder(EnergyVisualStyle.statusChipStroke, lineWidth: 0.5))
                        .help(plan)
                }
                Spacer(minLength: 6)
                if platform.showsData {
                    Text(platform.pointsText)
                        .font(EnergyTypography.Detail.rowValue)
                        .foregroundStyle(CreditAlert.isLow(platform.currentPoints())
                                         ? EnergyVisualStyle.railLowBalanceAccent : Color.primary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                        .layoutPriority(1)
                        .help("\(platform.pointsText) \(platform.balanceUnit)")
                    Text(platform.balanceUnit)
                        .font(EnergyTypography.Detail.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize()
                } else if platform.state == .loading {
                    Text("等待读取")
                        .font(EnergyTypography.Detail.caption)
                        .foregroundStyle(.secondary)
                }
            }

            if platform.showsData {
                if let expiry = platform.balance?.expiresAt {
                    VideoDeadlineRow(prefix: "积分到期", date: expiry, stale: !platform.state.isUsable)
                }
                if let update = platform.balance?.nextUpdateAt {
                    let estimated = platform.balance?.updateIsEstimated == true
                    VideoDeadlineRow(prefix: estimated ? "预计更新" : "额度更新", date: update,
                                     stale: !platform.state.isUsable, estimated: estimated)
                } else if let day = platform.balance?.estimatedUpdateDay {
                    Text("预计更新 " + day + "（按近两月发放推算）")
                        .font(EnergyTypography.Detail.caption)
                        .foregroundStyle(.secondary)
                } else if platform.kind == .xiaoyunque {
                    Text(VideoComputeText.update(nil))
                        .font(EnergyTypography.Detail.caption)
                        .foregroundStyle(.secondary)
                }
            }

            if !platform.state.isUsable, let stateMessage = platform.state.message {
                Text(VideoComputeText.sanitize(stateMessage))
                    .font(EnergyTypography.Detail.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if platform.needsRecovery {
                Text(platform.lastSuccessAt.map { "本次运行 · 平台余额上次读取成功于 \(VideoComputeText.dateTime($0))" }
                     ?? "本次运行尚未成功读取此平台余额")
                    .font(EnergyTypography.Detail.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                HStack {
                    Button(refreshing.contains(platform.kind) ? "正在重试…" : "重试此平台") { retry(platform.kind) }
                        .disabled(refreshing.contains(platform.kind))
                        .accessibilityLabel("重试\(platform.railTitle)")
                    Link("打开官网", destination: platform.kind.officialURL)
                        .accessibilityLabel("打开\(platform.railTitle)官网")
                }
                .controlSize(.small)
            }

            ForEach(platform.quotes.prefix(4)) { quote in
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

            if platform.quotes.count > 4 {
                Button("查看全部 \(platform.quotes.count) 档报价", action: openBudget)
                    .buttonStyle(.link)
                    .font(EnergyTypography.Detail.caption)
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

}

private struct VideoDeadlineRow: View {
    let prefix: String
    let date: Date
    let stale: Bool
    var estimated = false

    var body: some View {
        let title = "\(prefix) \(VideoComputeText.dateTime(date))"
        if date > .now {
            TimelineView(.periodic(from: .now, by: 1)) { context in
                label(title: title, now: context.date)
            }
        } else {
            label(title: title, now: .now)
        }
    }

    private func label(title: String, now: Date) -> some View {
        let tint = VideoComputeText.expiryIsUrgent(date, now: now)
            ? EnergyVisualStyle.expiryUrgent : EnergyVisualStyle.expiryApproaching
        let suffix = estimated ? " · 按近两月发放推断" : ""
        return Text("\(title) · \(VideoComputeText.countdown(to: date, now: now))\(suffix)")
            .font(EnergyTypography.Detail.caption)
            .foregroundStyle(stale ? Color.secondary : tint)
            .monospacedDigit()
            .fixedSize(horizontal: false, vertical: true)
    }
}
