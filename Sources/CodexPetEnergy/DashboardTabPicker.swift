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
