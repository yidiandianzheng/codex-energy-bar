import SwiftUI

/// Recommendation strip in the compact bar. Tapping opens the balance page so
/// the full reasoning and per-account levels are one click away.
struct CompactAdviceButton: View {
    let advice: UsageAdvice
    /// 网格最多展示 12 个账户；超出的账户在总览里查看。
    var moreAccounts: Int = 0
    let action: () -> Void
    @State private var hovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: "sparkles")
                    .font(EnergyTypography.Icon.tiny)
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
                Text(advice.recommendedID == nil ? advice.compactText : advice.headline)
                    .font(EnergyTypography.Mini.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(1)
                Spacer(minLength: 0)
                if moreAccounts > 0 {
                    Text("其余 \(moreAccounts) 个")
                        .font(EnergyTypography.Mini.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize()
                }
                Image(systemName: "chevron.right")
                    .font(EnergyTypography.Icon.tiny)
                    .foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, EnergyPanelLayout.contentInset)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            .background(hovered ? EnergyVisualStyle.hoverFill : .clear)
        }
        .buttonStyle(.plain)
        .onHover { hovered = $0 }
        .background(CompactActionRegion(target: .balance))
        .help(helpText)
        .accessibilityLabel(moreAccounts > 0 ? "查看使用建议与全部账户" : "查看使用建议")
        .accessibilityValue(accessibilityValue)
    }

    private var helpText: String {
        let more = moreAccounts > 0 ? "；其余 \(moreAccounts) 个账户在总览页查看" : ""
        return "本地规则给出的使用建议：\(advice.detail)\(more)"
    }

    private var accessibilityValue: String {
        moreAccounts > 0 ? "\(advice.compactText)，其余 \(moreAccounts) 个账户在总览页" : advice.compactText
    }
}

/// Compact entry to today's local Token page.
struct CompactTokenButton: View {
    let todayTokens: Int?
    let error: String?
    let action: () -> Void
    @State private var hovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 3) {
                Text("今日")
                    .font(EnergyTypography.Mini.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize()
                if error != nil, todayTokens != nil {
                    Image(systemName: "exclamationmark.circle")
                        .font(EnergyTypography.Icon.tiny)
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                }
                Text(todayTokens.map(TokenFormatting.compact) ?? (error == nil ? "…" : "失败"))
                    .font(EnergyTypography.Mini.signal)
                    .foregroundStyle(error == nil ? Color.primary : Color.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(1)
            }
            .padding(.horizontal, EnergyPanelLayout.contentInset)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            .background(hovered ? EnergyVisualStyle.hoverFill : .clear)
        }
        .buttonStyle(.plain)
        .onHover { hovered = $0 }
        .background(CompactActionRegion(target: .projects))
        .help("\(accessibilityValue)；单击查看详情，按住拖动")
        .accessibilityLabel("查看今日用量")
        .accessibilityValue(accessibilityValue)
    }

    private var accessibilityValue: String {
        if let todayTokens {
            let amount = "本机项目今日共 \(TokenFormatting.exact(todayTokens)) Token"
            return error == nil ? amount : "读取失败，显示上次统计。\(amount)"
        }
        return error == nil ? "正在读取本机项目 Token" : "本机项目今日 Token 读取失败"
    }
}
