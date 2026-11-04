import SwiftUI

/// Mini 条上的 AI 24小时待命。按选定方式让显示器休眠或保持可视，
/// AI 后台任务继续运行。确认态由 EnergyStore 管理，3 秒内点击两次才切换。
struct CompactNightWatchButton: View {
    var mode: NightWatchMode = .dark
    let isActive: Bool
    let isConfirming: Bool
    /// 确认态剩余秒数，来自 EnergyStore 的同一个倒计时任务。
    var confirmRemaining: Int = 0
    let elapsedText: String?
    var notice: String? = nil
    let action: () -> Void
    @State private var hovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: isActive ? "moon.fill" : "moon")
                    .font(EnergyTypography.Icon.compact)
                    .foregroundStyle(isActive ? Color.primary : Color.secondary)
                    .accessibilityHidden(true)
                Text("AI 24小时待命")
                    .font(EnergyTypography.Mini.caption)
                    .foregroundStyle(isActive ? Color.primary : Color.secondary)
                    .fixedSize()
                Text(statusText)
                    .font(EnergyTypography.Mini.caption)
                    .foregroundStyle(Color.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Spacer(minLength: 0)
                Text(buttonText)
                    .font(EnergyTypography.Mini.label)
                    .foregroundStyle(isConfirming || isActive ? Color.primary : Color.secondary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 2)
                    .background(
                        Capsule().fill(isConfirming || isActive ? EnergyVisualStyle.elevatedFill : Color.clear)
                    )
                    .overlay(
                        Capsule().stroke(EnergyVisualStyle.statusChipStroke, lineWidth: 0.5)
                    )
            }
            .padding(.horizontal, EnergyPanelLayout.contentInset)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            .background(hovered ? EnergyVisualStyle.hoverFill : .clear)
        }
        .buttonStyle(.plain)
        .onHover { hovered = $0 }
        .background(CompactActionRegion(target: .nightWatch))
        .help(helpText)
        .accessibilityLabel("AI 24小时待命")
        .accessibilityValue(isConfirming ? confirmationValue : accessibilityValue)
        .accessibilityHint(isConfirming ? "再次点击以执行" : "需要连续点击两次才能切换")
    }

    private var statusText: String {
        if isConfirming {
            guard confirmRemaining > 0 else { return isActive ? "再点一次确认关闭" : "再点一次确认开启" }
            return "再点一次 · \(confirmRemaining) 秒后取消"
        }
        return isActive ? (notice ?? elapsedText ?? "已待命") : (notice ?? "\(mode.title) · 更多可切换")
    }

    private var confirmationValue: String {
        guard confirmRemaining > 0 else { return "等待再次点击确认" }
        return "等待再次点击确认，\(confirmRemaining) 秒后自动取消"
    }

    private var buttonText: String {
        if isConfirming {
            let label = isActive ? "确认关闭" : "确认开启"
            return confirmRemaining > 0 ? "\(label) · \(confirmRemaining)" : label
        }
        return isActive ? "关闭" : "开启"
    }

    private var accessibilityValue: String {
        if isActive { return notice ?? "已待命，系统保持唤醒" }
        return notice ?? "当前\(mode.title)，待命方式可在更多菜单切换"
    }

    private var helpText: String {
        let confirmation = "为避免误触，需要在 3 秒内点击两次确认。"
        return "当前\(mode.title)。熄屏待命只阻止电脑空闲睡眠，并请求系统让显示器休眠；唤醒后可能需要解锁。可视待命保持屏幕亮着，方便观察。需要操作桌面的 AI 在锁屏后可能中断。\(confirmation)低电量自动退出；保持开盖，建议连接电源。"
    }
}
