import SwiftUI

struct DashboardTabPicker: View {
    let selection: EnergyPanelMode
    let select: (DashboardTab) -> Void
    @Namespace private var selectionNamespace
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme

    private var effectiveTab: DashboardTab { DashboardTab.tab(for: selection) }

    var body: some View {
        HStack(spacing: 2) {
            ForEach(DashboardTab.allCases) { tab in
                Button { select(tab) } label: {
                    Label(tab.title, systemImage: tab.systemImage)
                        .labelStyle(CompactTabLabelStyle(spacing: 3))
                        .font(EnergyTypography.Detail.tab.weight(effectiveTab == tab ? .semibold : .regular))
                        .foregroundStyle(effectiveTab == tab ? EnergyVisualStyle.computeAccent : .secondary)
                        .frame(maxWidth: .infinity, minHeight: 32).contentShape(Rectangle())
                        .background {
                            if effectiveTab == tab {
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .fill(colorScheme == .dark ? Color.white.opacity(0.12) : Color.white.opacity(0.95))
                                    .matchedGeometryEffect(id: "selection", in: selectionNamespace)
                                    .shadow(color: .black.opacity(0.07), radius: 2, y: 1)
                            }
                        }
                }.buttonStyle(.plain)
                    .accessibilityAddTraits(effectiveTab == tab ? .isSelected : [])
            }
        }.padding(3)
            .background(EnergyVisualStyle.subtleFill, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
            .animation(reduceMotion ? nil : EnergyVisualStyle.selectionAnimation, value: selection)
    }
}

/// 页签专用的紧凑排版：`Label` 默认给图标留约 8 pt 间距，七栏时每格只有 51.7 pt，
/// 「省钱灯」一定被截断。这里只收紧图标与文字的距离，图标与文字仍是同一个 Label，
/// 无障碍朗读与之前一致。
private struct CompactTabLabelStyle: LabelStyle {
    var spacing: CGFloat

    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: spacing) {
            configuration.icon
            configuration.title
        }
    }
}
