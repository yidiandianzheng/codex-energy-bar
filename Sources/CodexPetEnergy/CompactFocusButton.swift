import SwiftUI

/// Mini 条上的专注倒计时行。
///
/// 整行点击切换：未开始 → 开始，专注中 → 暂停，暂停中 → 继续，休息中 → 跳过休息。
/// 秒数由 TimelineView 自己走，不依赖窗口刷新频率，也不额外发布每秒状态。
struct CompactFocusButton: View {
    var state: WorkSessionState = .init()
    var settings: WorkSessionSettings = .default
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
            .background(CompactActionRegion(target: .focus))
            .help(helpText)
            .accessibilityLabel("专注倒计时")
            .accessibilityValue(accessibilityValue(now: context.date))
            .accessibilityHint(accessibilityHint)
        }
    }

    @ViewBuilder
    private func content(now: Date) -> some View {
        switch presentation {
        case .full:
            HStack(spacing: 5) {
                icon
                Text(title)
                    .font(EnergyTypography.Mini.label)
                    .foregroundStyle(.secondary)
                    .fixedSize()
                Text(state.remainingText(now: now, settings: settings))
                    .font(EnergyTypography.Mini.signal)
                    .foregroundStyle(.primary)
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                Spacer(minLength: 0)
                Text(chipTitle)
                    .font(EnergyTypography.Mini.label)
                    .foregroundStyle(state.isActive ? Color.primary : Color.secondary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 2)
                    .background(Capsule().fill(state.isActive ? EnergyVisualStyle.elevatedFill : .clear))
                    .overlay(Capsule().stroke(EnergyVisualStyle.statusChipStroke, lineWidth: 0.5))
            }
        case .compact:
            HStack(spacing: 5) {
                icon
                // 窄形态先保时间，短标签放不下就让位：时间才是这一项的信息本体。
                Text(state.remainingText(now: now, settings: settings))
                    .font(EnergyTypography.Mini.signal)
                    .foregroundStyle(.primary)
                    .monospacedDigit()
                    .lineLimit(1)
                    .layoutPriority(1)
                // 窄形态不再放文字标签：图标已表达语义，硬塞会截成「…」，
                // 完整文案在 full 形态和 tooltip 里。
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
        Image(systemName: symbol)
            .font(EnergyTypography.Icon.compact)
            .foregroundStyle(state.isActive ? Color.primary : Color.secondary)
            .accessibilityHidden(true)
    }

    private var symbol: String {
        if state.isPaused { return "pause.circle" }
        return state.phase == .resting ? "cup.and.saucer" : "timer"
    }

    private var shortTitle: String {
        if state.isPaused { return "已暂停" }
        switch state.phase {
        case .idle: return "开始"
        case .working: return state.isDeferred ? "稍后" : "专注"
        case .resting: return "休息"
        }
    }

    private var title: String {
        if state.isPaused { return "已暂停" }
        switch state.phase {
        case .idle: return "专注 \(settings.workMinutes) 分钟"
        case .working: return state.isDeferred ? "稍后提醒" : "专注中"
        case .resting: return "休息"
        }
    }

    private var chipTitle: String {
        if state.isPaused { return "继续" }
        switch state.phase {
        case .idle: return "开始"
        case .working: return "暂停"
        case .resting: return "跳过"
        }
    }

    private var helpText: String {
        let base = "工作 \(settings.workMinutes) 分钟、休息 \(settings.breakMinutes) 分钟，循环进行；到点静音提醒休息。"
        let action: String
        if state.isPaused {
            action = "当前已暂停，点击继续。"
        } else {
            switch state.phase {
            case .idle: action = "点击开始。"
            case .working: action = "点击暂停。"
            case .resting: action = "点击跳过这次休息。"
            }
        }
        let rounds = state.completedRounds > 0 ? "已完成 \(state.completedRounds) 轮。" : ""
        return base + action + rounds + "更多菜单可改时长、重置计时。"
    }

    private func accessibilityValue(now: Date) -> String {
        let remaining = state.remainingText(now: now, settings: settings)
        if state.isPaused { return "已暂停，剩余 \(remaining)" }
        switch state.phase {
        case .idle: return "未开始，\(settings.workMinutes) 分钟一轮"
        case .working: return state.isDeferred ? "稍后提醒，剩余 \(remaining)" : "专注中，剩余 \(remaining)"
        case .resting: return "休息中，剩余 \(remaining)"
        }
    }

    private var accessibilityHint: String {
        if state.isPaused { return "点击继续专注" }
        switch state.phase {
        case .idle: return "点击开始专注"
        case .working: return "点击暂停"
        case .resting: return "点击跳过休息"
        }
    }
}
