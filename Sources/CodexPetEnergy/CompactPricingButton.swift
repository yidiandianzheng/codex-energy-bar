import SwiftUI

/// Mini 优惠行：显示 DeepSeek 当前时段（谷时 / 峰时）与距下次峰谷切换的
/// 秒级倒计时。倒计时由 TimelineView 每秒驱动，不依赖 pricing snapshot
/// 的刷新频率；点击仍进入省钱灯页看完整折扣与免费时段。
struct CompactPricingButton: View {
    let snapshot: PricingSnapshot
    /// 状态条形态：由 `EnergyPanelLayout.statusStripPresentation(for:)` 按实际项数决定。
    var presentation: EnergyPanelLayout.StatusStripItemStyle = .full
    let action: () -> Void
    @State private var hovered = false

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            Button(action: action) {
                content(now: context.date)
                    .padding(.horizontal, presentation == .full ? 8 : 6)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                    .background(hovered ? EnergyVisualStyle.hoverFill : .clear)
            }
            .buttonStyle(.plain)
            .onHover { hovered = $0 }
            .background(CompactActionRegion(target: .pricing))
            .help(PricingPeriodCountdown.help(in: snapshot, now: context.date))
            .accessibilityLabel("DeepSeek 时段倒计时，查看省钱灯")
            .accessibilityValue(PricingPeriodCountdown.accessibilityValue(in: snapshot, now: context.date))
        }
    }

    @ViewBuilder
    private func content(now: Date) -> some View {
        switch presentation {
        case .full:
            HStack(spacing: 4) {
                icon
                Text("DeepSeek")
                    .font(EnergyTypography.Mini.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize()
                Text(PricingPeriodCountdown.periodTitle(in: snapshot))
                    .font(EnergyTypography.Mini.label)
                    .foregroundStyle(PricingPeriodCountdown.periodColor(in: snapshot))
                    .fixedSize()
                Text(PricingPeriodCountdown.text(in: snapshot, now: now))
                    .font(EnergyTypography.Mini.signal)
                    .foregroundStyle(.primary)
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .layoutPriority(1)
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(EnergyTypography.Icon.tiny)
                    .foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
            }
        case .compact:
            // 窄形态只省掉「DeepSeek」名称：时段标签（谷时 / 峰时）是这次改造的
            // 核心信息，不能退化成只有灯点颜色；时间仍拿 layoutPriority 保证不被压缩。
            HStack(spacing: 4) {
                icon
                Text(PricingPeriodCountdown.periodTitle(in: snapshot))
                    .font(EnergyTypography.Mini.label)
                    .foregroundStyle(PricingPeriodCountdown.periodColor(in: snapshot))
                    .fixedSize()
                Text(PricingPeriodCountdown.text(in: snapshot, now: now))
                    .font(EnergyTypography.Mini.signal)
                    .foregroundStyle(.primary)
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .layoutPriority(1)
                Spacer(minLength: 0)
            }
        case .icon:
            HStack(spacing: 0) {
                icon
                Spacer(minLength: 0)
            }
        }
    }

    private var icon: some View {
        // Mini 条保持单色：灯只保留形状（实心 / 半实心 / 空心），颜色统一用次要色，
        // 和账户、视频行的文字层级一致。红绿黄价格灯只留在「省钱灯」页。
        Image(systemName: PricingLightStyle.symbol(for: PricingPeriodCountdown.light(in: snapshot)))
            .font(EnergyTypography.Icon.compact)
            .foregroundStyle(.secondary)
            .accessibilityHidden(true)
    }
}
