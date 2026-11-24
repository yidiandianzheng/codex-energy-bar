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
            Button(action: action) {
                content(now: context.date)
                    .foregroundStyle(EnergyVisualStyle.computeAccent)
                    .padding(.horizontal, presentation == .full ? 8 : 6)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .contentShape(Rectangle())
                    .background(hovered ? EnergyVisualStyle.hoverFill : .clear)
            }
            .buttonStyle(.plain).onHover { hovered = $0 }
            .background(CompactActionRegion(target: .radar))
            .help("按来源预告时刻倒数；单击查看依据，按住拖动窗口。实际到账仍需确认。")
            .accessibilityLabel("来源预告倒计时，查看预告依据")
            .accessibilityValue(snapshot?.countdownText(now: context.date) ?? "预告待更新")
        }
    }

    @ViewBuilder
    private func content(now: Date) -> some View {
        switch presentation {
        case .full:
            HStack(spacing: 5) {
                icon
                if let target = snapshot?.countdownTarget(now: now), target > now {
                    Text("来源预告倒计时")
                        .font(EnergyTypography.Mini.label).foregroundStyle(.secondary).fixedSize()
                }
                Text(value(now: now))
                    .font(EnergyTypography.Mini.signal)
                    .foregroundStyle(.primary)
                    .monospacedDigit().lineLimit(1)
                    .minimumScaleFactor(reservesTimeFirst ? 0.6 : 0.85)
                    .layoutPriority(reservesTimeFirst ? 1 : 0)
                Spacer(minLength: 0)
            }
        case .compact:
            HStack(spacing: 5) {
                icon
                Text(value(now: now))
                    .font(EnergyTypography.Mini.signal)
                    .foregroundStyle(.primary)
                    .monospacedDigit()
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .minimumScaleFactor(reservesTimeFirst ? 0.6 : 1)
                    .layoutPriority(reservesTimeFirst ? 1 : 0)
                Spacer(minLength: 0)
            }
        case .icon:
            HStack(spacing: 0) {
                icon
                Spacer(minLength: 0)
            }
        }
    }

    private func value(now: Date) -> String {
        snapshot?.countdownValue(now: now) ?? "预告待更新"
    }

    private var icon: some View {
        Image(systemName: "clock.arrow.circlepath")
            .font(EnergyTypography.Icon.compact)
            .foregroundStyle(.secondary)
    }
}
