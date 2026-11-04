import SwiftUI

/// 面板顶部的拖拽提示：一根居中的短横线。
///
/// 以前这里是一个 `circle.grid.2x2` 图标，挂在网格左侧、垂直居中于整块网格，
/// 结果正好落在第二行数字旁边，读起来像「⠿195.1」。改成顶部居中的横线后，
/// 它不占水平空间，也不会和任何一列数字抢位置。
/// 功能没有变化：按住面板任意位置都能拖动，这里只是可发现性提示。
struct PanelDragMark: View {
    @State private var hovered = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Capsule()
            .fill(hovered ? EnergyVisualStyle.statusChipStroke : EnergyVisualStyle.strongHairline)
            .frame(width: 24, height: 2)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
            .onHover { hovered = $0 }
            .animation(reduceMotion ? nil : EnergyVisualStyle.quickAnimation, value: hovered)
            .help("按住拖动算力环")
            .accessibilityHidden(true)
    }
}
