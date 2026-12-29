import SwiftUI

struct CompactRadarButton: View {
    let snapshot: ResetRadarSnapshot?
    let loading: Bool
    let action: () -> Void
    @State private var hovered = false

    var body: some View {
        TimelineView(.periodic(from: .now, by: snapshot?.alertRows(now: .now).isEmpty == false ? 1 : 60)) { context in
            let codex = snapshot?.alertPercentText(now: context.date)
            let ag = snapshot?.ag.label(context.date, alertsOnly: true)
            let alert = codex != nil || ag != nil
            Button(action: action) {
                HStack(alignment: .firstTextBaseline, spacing: 5) {
                    if let ag {
                        Image(systemName: "exclamationmark.triangle.fill").font(EnergyTypography.Icon.tiny)
                        if let codex {
                            Text("Codex " + codex).font(EnergyTypography.Mini.label)
                            Text("·")
                        }
                        Text("反重力 " + ag).font(EnergyTypography.Mini.label)
                            .lineLimit(1).minimumScaleFactor(0.78)
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.right").font(EnergyTypography.Icon.tiny)
                    } else if alert {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(EnergyTypography.Mini.caption)
                            .accessibilityHidden(true)
                        Text("Codex 重置")
                            .font(EnergyTypography.Mini.caption)
                        Text(snapshot?.alertPercentText(now: context.date) ?? "")
                            .font(EnergyTypography.Mini.signal)
                            .monospacedDigit().fixedSize()
                        Text(snapshot?.alertWindowText(now: context.date) ?? "")
                            .font(EnergyTypography.Mini.caption)
                            .monospacedDigit()
                            .lineLimit(1).minimumScaleFactor(0.8)
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.right").font(EnergyTypography.Icon.tiny)
                            .accessibilityHidden(true)
                    } else if let snapshot, let probability = snapshot.probability(now: context.date) {
                        Text(snapshot.probabilityTitle(now: context.date))
                            .font(EnergyTypography.Mini.caption)
                            .foregroundStyle(snapshot.forecastIsFresh(now: context.date) ? Color.secondary : EnergyVisualStyle.warningAccent)
                        Text("\(probability)%")
                            .font(EnergyTypography.Mini.signal)
                            .monospacedDigit().fixedSize()
                            .foregroundStyle(snapshot.forecastIsFresh(now: context.date) ? EnergyVisualStyle.computeAccent : .primary)
                        Text(snapshot.compactForecastDetail(now: context.date))
                            .font(EnergyTypography.Mini.caption)
                            .monospacedDigit()
                            .foregroundStyle(Color.secondary)
                            .lineLimit(1).minimumScaleFactor(1)
                    } else {
                        Image(systemName: "dot.radiowaves.left.and.right").font(EnergyTypography.Mini.caption)
                        Text(snapshot?.compactText(now: context.date) ?? (loading ? "重置雷达 · 同步中" : "重置雷达 · 暂无数据"))
                            .font(EnergyTypography.Mini.label).lineLimit(1).minimumScaleFactor(1)
                    }
                    if !alert {
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.right").font(EnergyTypography.Icon.tiny)
                    }
                }
                .foregroundStyle(alert ? Color.white
                                 : (snapshot?.forecastIsFresh(now: context.date) == true ? EnergyVisualStyle.computeAccent : .secondary))
                .padding(.horizontal, EnergyPanelLayout.contentInset)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(alertBackground(alert, hovered: hovered))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain).onHover { hovered = $0 }
            .background(CompactActionRegion(target: .radar))
            .help("单击查看重置消息与预测依据，按住可拖动。时间为北京时间；来源预告与概率独立，实际到账以账户额度为准。")
            .accessibilityLabel(!alert ? "查看重置雷达与预测依据" : "重置概率提醒，查看重置雷达")
            .accessibilityValue(alert ? [codex.map { "Codex " + $0 }, ag.map { "反重力 " + $0 }].compactMap { $0 }.joined(separator: "，")
                                : snapshot?.compactText(now: context.date) ?? "暂无数据")
        }
    }

    /// 高概率提醒用红底白字填满整行：Mini 横条里其它账户再多也不会把它挤成次要色。
    @ViewBuilder
    private func alertBackground(_ alert: Bool, hovered: Bool) -> some View {
        if alert {
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(EnergyVisualStyle.railLowBalanceAccent.opacity(hovered ? 1 : 0.92))
        } else {
            Rectangle().fill(hovered ? EnergyVisualStyle.hoverFill : .clear)
        }
    }
}
