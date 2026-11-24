import AppKit
import SwiftUI

/// 算力提醒卡的数据源：一到两行事件加两个出口，控制器在发提醒时一次性填好。
@MainActor
final class ComputeReminderCardModel: ObservableObject {
    struct Row: Equatable {
        let title: String
        let body: String
    }

    @Published var rows: [Row]
    /// 同刻挤进第三条及以后的事件：仍然算已提醒，只在卡上说明，不叠新窗口。
    @Published var overflow: Int
    let openOverview: () -> Void
    let dismiss: () -> Void

    init(rows: [Row], overflow: Int, openOverview: @escaping () -> Void, dismiss: @escaping () -> Void) {
        self.rows = rows
        self.overflow = overflow
        self.openOverview = openOverview
        self.dismiss = dismiss
    }
}

/// 视频算力到期 / 刷新提醒的应用内卡片：不占全屏、不抢焦点、不出声，
/// 停留到用户点掉或 10 分钟自动收起。
struct ComputeReminderCard: View {
    @ObservedObject var model: ComputeReminderCardModel

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "clock.arrow.circlepath")
                    .font(EnergyTypography.Icon.standard)
                    .foregroundStyle(.primary)
                    .accessibilityHidden(true)
                Text("算力刷新提醒")
                    .font(EnergyTypography.Detail.section)
                    .foregroundStyle(.primary)
                Spacer(minLength: 8)
            }

            ForEach(Array(model.rows.enumerated()), id: \.offset) { _, row in
                VStack(alignment: .leading, spacing: 2) {
                    Text(row.title)
                        .font(EnergyTypography.Detail.label)
                        .foregroundStyle(.primary)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(row.body)
                        .font(EnergyTypography.Detail.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            if model.overflow > 0 {
                Text("另有 \(model.overflow) 条，可在菜单「算力刷新提醒 → 查看已排提醒」里看")
                    .font(EnergyTypography.Detail.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            HStack(spacing: 8) {
                // 与休息卡同一颗胶囊按钮，不再写第二套样式。
                BreakCardButton(title: "知道了", prominent: false, action: model.dismiss)
                BreakCardButton(title: "查看总览", prominent: true, action: model.openOverview)
                Spacer(minLength: 0)
            }
        }
        .padding(14)
        .frame(width: 320, alignment: .leading)
        .energyPanelSurface(cornerRadius: 18)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("算力刷新提醒")
        .accessibilityValue(model.rows.map { "\($0.title)，\($0.body)" }.joined(separator: "；"))
    }
}

/// 一张置顶、不抢焦点的小窗。与休息卡用同一套面板参数，位置放在屏幕顶边那条空带上。
@MainActor
final class ComputeReminderPanel {
    private var panel: NSPanel?
    private var hosting: NSHostingView<ComputeReminderCard>?
    private var autoDismiss: DispatchWorkItem?

    var isVisible: Bool { panel?.isVisible ?? false }

    /// 同刻多事件由控制器合并成一份内容；这里只更新已有窗口，不叠第二张。
    func show(model: ComputeReminderCardModel) {
        autoDismiss?.cancel()
        if panel == nil {
            let hosting = NSHostingView(rootView: ComputeReminderCard(model: model))
            hosting.layoutSubtreeIfNeeded()
            let fitting = hosting.fittingSize
            let size = NSSize(width: max(300, fitting.width), height: max(96, fitting.height))
            let panel = NSPanel(
                contentRect: CGRect(origin: .zero, size: size),
                styleMask: [.borderless, .nonactivatingPanel],
                backing: .buffered,
                defer: false
            )
            panel.contentView = hosting
            panel.isOpaque = false
            panel.backgroundColor = .clear
            panel.hasShadow = true
            panel.level = .floating
            panel.hidesOnDeactivate = false
            panel.isReleasedWhenClosed = false
            panel.isMovableByWindowBackground = true
            panel.becomesKeyOnlyIfNeeded = true
            panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
            panel.title = "算力刷新提醒"
            position(panel, size: size)
            self.hosting = hosting
            self.panel = panel
        } else {
            // 已经有一张卡：换内容并重新计时，绝不叠第二张窗口。
            hosting?.rootView = ComputeReminderCard(model: model)
        }
        panel?.orderFrontRegardless()
        armAutoDismiss()
    }

    func hide() {
        autoDismiss?.cancel()
        autoDismiss = nil
        panel?.orderOut(nil)
        panel = nil
        hosting = nil
    }

    /// 停留到用户点掉，最长 10 分钟；期间再发提醒只换内容并重新计时。
    private func armAutoDismiss() {
        let task = DispatchWorkItem { [weak self] in self?.hide() }
        autoDismiss = task
        DispatchQueue.main.asyncAfter(deadline: .now() + VideoReminderTiming.cardAutoDismiss, execute: task)
    }

    /// 顶部居中。休息卡的顶边固定在可见区上沿往下 140 pt，所以这里贴着上沿放下自己，
    /// 两张卡不会叠在一起；窗口被拖走后不再纠正位置。
    private func position(_ panel: NSPanel, size: NSSize) {
        guard let visible = (NSScreen.main ?? NSScreen.screens.first)?.visibleFrame else { return }
        panel.setFrameOrigin(CGPoint(
            x: visible.midX - size.width / 2,
            y: visible.maxY - size.height - 8
        ))
    }
}
