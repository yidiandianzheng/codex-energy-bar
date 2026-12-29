import SwiftUI

extension BalanceReading {
    /// 精度较低的显示格式可能把低于提醒线的积分四舍五入到线上的整数。
    func formattedBalanceValue(_ text: String) -> String {
        balanceAlert?.display(text, amount: numericValue) ?? text
    }

    var displayValueText: String? { valueText.map(formattedBalanceValue) }
}

/// One account cell in the redesigned compact bar: title above, big number
/// below, whole cell clickable.
struct CompactAccountCell: View {
    let reading: BalanceReading
    let isRecommended: Bool
    let target: CompactActionTarget
    /// Nine simultaneously open clients leave about 61 pt per cell. In that
    /// transient case drop the window suffix from the title and shorten large
    /// balances so the cell never truncates its headline number.
    var isDense = false
    let action: () -> Void
    @State<Bool> private var hovered = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// 侧边条数值列的两种显示形态，由 `railValue(for:)` 决定。
    enum RailValue: Equatable {
        case message(String)
        case number(String)
    }

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 2) {
                    if isRecommended {
                        Image(systemName: "sparkles")
                            .font(EnergyTypography.Icon.tiny)
                            .foregroundStyle(.primary)
                            .accessibilityHidden(true)
                    }
                    Text(shortTitle)
                        .font(EnergyTypography.Mini.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(isDense ? 0.8 : 1)
                }
                HStack(alignment: .firstTextBaseline, spacing: 1) {
                    if let prefix = Self.unitPrefix(for: reading) {
                        Text(prefix).font(EnergyTypography.Mini.unit).foregroundStyle(.secondary)
                    }
                    Text(valueText)
                        .font(EnergyTypography.Mini.value)
                        .foregroundStyle(reading.hasLowBalance ? EnergyVisualStyle.railLowBalanceAccent : (isAvailable ? Color.primary : Color.secondary))
                        .lineLimit(1)
                        .minimumScaleFactor(isDense ? 0.65 : 0.85)
                }
                Text(secondaryText ?? " ")
                    .font(EnergyTypography.Mini.sub)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(1)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .padding(.horizontal, 4)
            .contentShape(Rectangle())
            .background(
                hovered ? EnergyVisualStyle.hoverFill : Color.clear,
                in: RoundedRectangle(cornerRadius: 6, style: .continuous))
        }
        .background(CompactActionRegion(target: target))
        .buttonStyle(EnergyPressStyle())
        .onHover { hovered = $0 }
        .animation(reduceMotion ? nil : EnergyVisualStyle.quickAnimation, value: hovered)
        .help(helpText)
        .accessibilityLabel("\(reading.title)账户详情")
        .accessibilityValue(accessibilityValue)
    }

    private var isAvailable: Bool {
        reading.hasReading
    }

    private var stateText: String {
        switch reading.state {
        case .ok: return ""
        case .stale: return "旧数据"
        case .loading: return "读取中"
        case .unconfigured: return "未配置"
        case .failed(let message): return message.contains("未运行") || message.contains("启动") ? "未运行" : "读取失败"
        }
    }

    private var shortTitle: String {
        // "豆包 5h" / "Codex 7d": name the window the headline number belongs
        // to, so the two quotas are never mixed up. The dense five-account bar
        // keeps only the account name to avoid a truncated title.
        guard !isDense else { return reading.title }
        guard let tag = primaryWindow?.shortTag else { return reading.title }
        return "\(reading.title) \(tag)"
    }

    private var valueText: String {
        Self.formattedValue(for: reading, isDense: isDense)
    }

    /// 横条与侧边条共用的数值文案：状态降级、积分保留一位小数、
    /// 窄行里把长余额压缩成 K/M/B，避免截断。
    static func formattedValue(for reading: BalanceReading, isDense: Bool) -> String {
        let numeric = reading.numericValue.flatMap { $0.isFinite ? $0 : nil }
        switch reading.state {
        case .ok, .stale:
            if ["qwenwork", "qoder", "trae"].contains(reading.id), let number = numeric {
                // Keep the exact balance (one decimal) instead of "2K"; this is
                // the number the user checks against 千问办公 itself.
                return reading.formattedBalanceValue(String(format: "%.1f", number))
            }
            if isDense, ["deepseek", "workbuddy", "workbuddyintl", "dumate"].contains(reading.id),
               let number = numeric {
                return reading.formattedBalanceValue(compactDecimal(number))
            }
            switch reading.id {
            case "deepseek":
                if let number = numeric { return reading.formattedBalanceValue(compactDecimal(number)) }
            case "workbuddy", "workbuddyintl", "dumate":
                if let number = numeric { return reading.formattedBalanceValue(compactDecimal(number)) }
            default:
                break
            }
            if let value = reading.displayValueText {
                return reading.unitSuffix == "%" ? "\(value)%" : value
            }
            return "—"
        case .loading:
            return "…"
        case .unconfigured, .failed:
            return "—"
        }
    }

    /// rail 账户行的显示形态：状态短词走 `Mini.unit` 字号，
    /// 数字走 `Mini.value` 字号。字号判定留在视图，取值全部在这里，自检才测得到。
    static func railValue(for reading: BalanceReading) -> RailValue {
        switch reading.state {
        case .failed: return .message("失败")
        case .unconfigured: return .message("没充值")
        case .loading: return .message("…")
        case .ok, .stale:
            let numeric = reading.numericValue.flatMap { $0.isFinite ? $0 : nil }
            if let number = numeric, railCreditIDs.contains(reading.id) {
                return .number(reading.formattedBalanceValue(railGrouped(number, keepsDecimal: true)))
            }
            // 其余账户沿用横条同一套文案：百分比、¥ 金额、千问办公 / Qoder / Trae
            // 的完整数字都不变，只把横条为窄行准备的 K / M 缩写还原成同值完整数字。
            let shared = formattedValue(for: reading, isDense: true)
            if let number = numeric, railIsAbbreviated(shared) {
                return .number(reading.formattedBalanceValue(railGrouped(number, keepsDecimal: false)))
            }
            return .number(shared)
        }
    }

    /// 积分型账户：数值直接来自客户端的积分读数。
    private static let railCreditIDs: Set<String> = ["workbuddy", "workbuddyintl", "dumate"]

    /// 缩写判据：横条把 1000 以上的余额压成 "1.7K" / "12.3K" 之类，尾巴一定是单位字母。
    private static func railIsAbbreviated(_ text: String) -> Bool {
        guard let last = text.last else { return false }
        return "KMBTP".contains(last)
    }

    /// 侧边条的数字写法：完整位数 + 千分位逗号，绝不用 K / M。
    /// `keepsDecimal: true`（积分）固定 1 位小数，`1729.72 → "1,729.7"`，和总览卡、
    /// help 文案同一口径；`false`（金额）只在真有小数时才带小数，`640 → "640"`，
    /// 与横条在 1000 以下给出的文案逐字相同，只是不再缩写。
    static func railGrouped(_ number: Double, keepsDecimal: Bool) -> String {
        let rounded = (number * 10).rounded() / 10
        let formatter = NumberFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.numberStyle = .decimal
        formatter.usesGroupingSeparator = true
        formatter.groupingSize = 3
        formatter.groupingSeparator = ","
        formatter.maximumFractionDigits = 1
        formatter.minimumFractionDigits = keepsDecimal || rounded != rounded.rounded() ? 1 : 0
        return formatter.string(from: NSNumber(value: rounded)) ?? String(format: "%.1f", rounded)
    }

    /// 只有 DeepSeek 的余额需要单独显示 ¥ 前缀；侧边条沿用同一条规则。
    static func unitPrefix(for reading: BalanceReading) -> String? {
        guard reading.id == "deepseek", reading.hasReading else { return nil }
        return reading.unitPrefix
    }

    /// 竖条数值的单位口径。
    ///
    /// 竖条那一列混着四种量纲：`79%`（配额百分比）、`¥15.9`（余额）、`1,729.7`
    /// （积分）、`50,130`（积分 / token），扫读时分不清哪个是哪个。数值列只有
    /// 72 pt，「1,729.7」实测已经占 66 pt，加任何后缀都会触发缩小字号或截断，
    /// 所以**不改视觉**，把口径放到 help 与 `accessibilityValue` 里（两处同源，
    /// 都从这里取）。空字符串表示「这行没有可描述的真实读数」。
    static func railValueDescription(for reading: BalanceReading) -> String {
        guard case .number(let shown) = railValue(for: reading) else { return "" }
        // 百分比文案已经自带「%」，只需要补「剩余」两个字的语义。
        if reading.unitSuffix?.contains("%") == true { return "剩余 \(shown)" }
        if let prefix = reading.unitPrefix { return "余额 \(prefix)\(shown)" }
        let suffix = (reading.unitSuffix ?? "").trimmingCharacters(in: .whitespaces)
        return suffix.isEmpty ? shown : "\(shown) \(suffix)"
    }

    /// Second line: the quota window that is *not* the headline, otherwise the
    /// unit the headline number is measured in. The headline window is found by
    /// its explicit marker, falling back to a percentage match so accounts that
    /// only publish "current window" stay correct.
    private var secondaryText: String? {
        guard reading.hasReading else { return stateText }
        if case .stale = reading.state { return "旧数据" }
        if reading.windows.count > 1, let other = secondaryWindow {
            return "\(other.shortTag) \(other.remainingPercent)%"
        }
        switch reading.id {
        case "workbuddy", "workbuddyintl", "dumate": return "积分"
        case "deepseek": return "余额"
        case "qwenwork", "qoder", "trae": return "积分"
        default: return nil
        }
    }

    private var secondaryWindow: BalanceWindowReading? {
        guard let primary = primaryWindow else { return nil }
        return reading.windows.first { $0.id != primary.id }
    }

    private var primaryWindow: BalanceWindowReading? {
        guard reading.windows.count > 1 else { return nil }
        if let marked = reading.windows.first(where: { $0.isPrimary }) { return marked }
        if let percent = reading.percent,
           let matched = reading.windows.first(where: { $0.remainingPercent == percent }) {
            return matched
        }
        return reading.windows.first
    }

    /// Keeps one decimal on small balances so a leftover ¥0.90 never reads as
    /// ¥1, while large round numbers stay short.
    private static func compactDecimal(_ number: Double) -> String {
        let units: [(Double, String)] = [(1_000_000_000_000_000, "P"), (1_000_000_000_000, "T"), (1_000_000_000, "B"), (1_000_000, "M"), (1_000, "K")]
        for (index, unit) in units.enumerated() where abs(number) >= unit.0 {
            let value = number / unit.0
            let scaled = abs(value) >= 999.5 && index > 0 ? value / 1_000 : value
            let suffix = abs(value) >= 999.5 && index > 0 ? units[index - 1].1 : unit.1
            var text = String(format: abs(scaled) >= 10 ? "%.0f" : "%.1f", scaled)
            if text.hasSuffix(".0") { text.removeLast(2) }
            return text + suffix
        }
        let rounded = (number * 10).rounded() / 10
        if rounded == rounded.rounded() && abs(rounded) >= 100 {
            return String(Int(rounded))
        }
        return String(format: "%.1f", rounded)
    }

    private var helpText: String {
        "\(isRecommended ? "推荐使用；" : "")\(reading.stateMessage ?? "") 单击打开\(reading.title)；按住可拖动算力条"
    }

    private var accessibilityValue: String {
        switch reading.state {
        case .ok, .stale:
            let value = [reading.unitPrefix, reading.displayValueText, reading.unitSuffix].compactMap { $0 }.joined()
            return [isRecommended ? "推荐使用" : nil, value, secondaryText].compactMap { $0 }.joined(separator: "，")
        case .loading:
            return "正在读取"
        case .unconfigured(let message), .failed(let message):
            return message
        }
    }
}
