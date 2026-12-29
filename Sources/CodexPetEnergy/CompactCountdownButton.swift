import SwiftUI

struct CompactCountdownButton: View {
    let snapshot: ResetRadarSnapshot?
    /// 状态条形态：由 `EnergyPanelLayout.statusStripPresentation(for:)` 按实际项数决定。
    var presentation: EnergyPanelLayout.StatusStripItemStyle = .full
    /// 竖条状态行空间更紧：时间必须优先完整显示，宁可缩小也不能截成「09…」。
    var reservesTimeFirst = false
    let action: () -> Void
    @State private var hovered = false

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let alert = snapshot?.alert(now: context.date) != nil
            Button(action: action) {
                content(now: context.date, alert: alert)
                    .foregroundStyle(alert ? EnergyVisualStyle.railLowBalanceAccent : EnergyVisualStyle.computeAccent)
                    .padding(.horizontal, presentation == .full ? 8 : 6)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .contentShape(Rectangle())
                    .background(hovered ? EnergyVisualStyle.hoverFill : .clear)
            }
            .buttonStyle(.plain).onHover { hovered = $0 }
            .background(CompactActionRegion(target: .radar))
            .help("按来源给出的时刻倒数；单击查看依据，按住拖动窗口。实际到账仍需确认。")
            .accessibilityLabel("重置倒计时，查看预告依据")
            .accessibilityValue(snapshot?.countdownText(now: context.date) ?? "预告待更新")
        }
    }

    @ViewBuilder
    private func content(now: Date, alert: Bool) -> some View {
        switch presentation {
        case .full:
            HStack(spacing: 5) {
                icon(alert: alert)
                if let target = snapshot?.countdownTarget(now: now), target > now {
                    Text(snapshot?.countdownLabel(now: now) ?? "来源预告倒计时")
                        .font(EnergyTypography.Mini.label).foregroundStyle(.secondary).fixedSize()
                }
                Text(value(now: now))
                    .font(EnergyTypography.Mini.signal)
                    .foregroundStyle(alert ? EnergyVisualStyle.railLowBalanceAccent : .primary)
                    .monospacedDigit().lineLimit(1)
                    .minimumScaleFactor(reservesTimeFirst ? 0.6 : 0.85)
                    .layoutPriority(reservesTimeFirst ? 1 : 0)
                Spacer(minLength: 0)
            }
        case .compact:
            HStack(spacing: 5) {
                icon(alert: alert)
                Text(value(now: now))
                    .font(EnergyTypography.Mini.signal)
                    .foregroundStyle(alert ? EnergyVisualStyle.railLowBalanceAccent : .primary)
                    .monospacedDigit()
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .minimumScaleFactor(reservesTimeFirst ? 0.6 : 1)
                    .layoutPriority(reservesTimeFirst ? 1 : 0)
                Spacer(minLength: 0)
            }
        case .icon:
            if let target = snapshot?.countdownTarget(now: now),
               target > now && target.timeIntervalSince(now) <= 10800 {
                Text(value(now: now))
                    .font(EnergyTypography.Reminder.countdown)
                    .monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
            } else {
                HStack(spacing: 0) {
                    icon(alert: alert)
                    Spacer(minLength: 0)
                }
            }
        }
    }

    private func value(now: Date) -> String {
        snapshot?.countdownValue(now: now) ?? "预告待更新"
    }

    private func icon(alert: Bool) -> some View {
        Image(systemName: alert ? "exclamationmark.triangle.fill" : "clock.arrow.circlepath")
            .font(EnergyTypography.Icon.compact)
            .foregroundStyle(alert ? EnergyVisualStyle.railLowBalanceAccent : .secondary)
    }
}
