import AppKit
import SwiftUI

/// 休息卡片的数据源。控制器每秒刷新 `remaining`，卡片只负责显示、换一句与两个按钮。
@MainActor
final class BreakCardModel: ObservableObject {
    @Published var workMinutes: Int
    @Published var remaining: TimeInterval
    @Published var canPostpone: Bool
    @Published var slogan: BreakSlogan
    let skip: () -> Void
    let postpone: () -> Void
    let reroll: () -> Void

    init(workMinutes: Int, remaining: TimeInterval, canPostpone: Bool, slogan: BreakSlogan,
         skip: @escaping () -> Void, postpone: @escaping () -> Void, reroll: @escaping () -> Void) {
        self.workMinutes = workMinutes
        self.remaining = remaining
        self.canPostpone = canPostpone
        self.slogan = slogan
        self.skip = skip
        self.postpone = postpone
        self.reroll = reroll
    }
}

/// 工作到点后弹出的提醒卡片：不占全屏、不抢焦点，用于关闭咸鱼或默认跟随系统减少动态效果时。
/// 中间那句标语可以点，也可以按「换一句」再抽一条。
struct BreakReminderCard: View {
    @ObservedObject var model: BreakCardModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var sloganHovered = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "cup.and.saucer.fill")
                    .font(EnergyTypography.Icon.standard)
                    .foregroundStyle(.primary)
                    .accessibilityHidden(true)
                Text("该休息了")
                    .font(EnergyTypography.Detail.section)
                    .foregroundStyle(.primary)
                Spacer(minLength: 8)
                Text("已专注 \(model.workMinutes) 分钟")
                    .font(EnergyTypography.Detail.caption)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }

            Button(action: reroll) {
                Text(model.slogan.text)
                    .font(EnergyTypography.Detail.body)
                    .foregroundStyle(.primary)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 2)
                    .background(sloganHovered ? EnergyVisualStyle.hoverFill : .clear,
                                in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .onHover { sloganHovered = $0 }
            .help("点一下换一句")
            .accessibilityLabel("休息标语：\(model.slogan.text)")
            .accessibilityHint("点按换一句")
            .contentTransition(.opacity)
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.18), value: model.slogan.text)

            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(model.slogan.style.title)
                    .font(EnergyTypography.Detail.caption)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 1)
                    .overlay(Capsule().stroke(EnergyVisualStyle.statusChipStroke, lineWidth: 0.5))
                Text(WorkSessionClock.text(model.remaining))
                    .font(EnergyTypography.Detail.rowValue)
                    .foregroundStyle(.primary)
                    .monospacedDigit()
                Text("后开始下一轮")
                    .font(EnergyTypography.Detail.caption)
                    .foregroundStyle(.secondary)
                Spacer(minLength: 0)
            }

            HStack(spacing: 8) {
                BreakCardButton(title: "换一句", prominent: false, action: reroll)
                BreakCardButton(title: "跳过休息", prominent: true, action: model.skip)
                if model.canPostpone {
                    BreakCardButton(title: "5 分钟后提醒", prominent: false, action: model.postpone)
                }
                Spacer(minLength: 0)
            }
        }
        .padding(16)
        .frame(width: 320, alignment: .leading)
        .energyPanelSurface(cornerRadius: 18)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("该休息了")
        .accessibilityValue("\(model.slogan.text)，已专注 \(model.workMinutes) 分钟，\(WorkSessionClock.text(model.remaining)) 后开始下一轮")
    }

    private func reroll() {
        if reduceMotion {
            model.reroll()
        } else {
            withAnimation(.easeInOut(duration: 0.18)) { model.reroll() }
        }
    }
}

/// 浮卡右下角的胶囊按钮。休息卡与算力提醒卡共用这一颗，样式只在这里写一遍。
struct BreakCardButton: View {
    let title: String
    var prominent = false
    let action: () -> Void
    @State private var hovered = false

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(EnergyTypography.Detail.chip)
                .foregroundStyle(prominent ? Color.primary : Color.secondary)
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .background(Capsule().fill(prominent ? EnergyVisualStyle.elevatedFill : .clear))
                .overlay(Capsule().stroke(EnergyVisualStyle.statusChipStroke, lineWidth: 0.5))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .onHover { hovered = $0 }
        .background(hovered ? EnergyVisualStyle.hoverFill : .clear, in: Capsule())
        .help(title)
    }
}

/// 一张置顶、不抢焦点的小窗。休息结束或用户跳过时立即收起。
@MainActor
final class BreakReminderPanel {
    private var panel: NSPanel?

    var isVisible: Bool { panel?.isVisible ?? false }

    func show(model: BreakCardModel) {
        if let panel {
            panel.orderFrontRegardless()
            return
        }
        let hosting = NSHostingView(rootView: BreakReminderCard(model: model))
        hosting.layoutSubtreeIfNeeded()
        let fitting = hosting.fittingSize
        let size = NSSize(width: max(300, fitting.width), height: max(118, fitting.height))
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
        panel.title = "该休息了"
        position(panel, size: size)
        panel.orderFrontRegardless()
        self.panel = panel
    }

    func hide() {
        panel?.orderOut(nil)
        panel = nil
    }

    /// 屏幕上缘居中，避开右下角的 Mini 条；窗口被拖走后不再纠正位置。
    private func position(_ panel: NSPanel, size: NSSize) {
        guard let visible = (NSScreen.main ?? NSScreen.screens.first)?.visibleFrame else { return }
        panel.setFrameOrigin(CGPoint(
            x: visible.midX - size.width / 2,
            y: visible.maxY - size.height - 140
        ))
    }
}
