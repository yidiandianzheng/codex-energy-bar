import SwiftUI

/// 贴边竖条形态：每个可见账户占一行，宽度固定 168 pt。
///
/// 语义上仍是 `compact`——这里只是把三列网格换成竖排列表。
/// 窗口尺寸和贴边位置由 `EnergyPanelController` 决定，视图只负责渲染
/// 控制器算好的行数，保证窗口高度与内容永远一致。
struct SideRailView: View {
    let readings: [BalanceReading]
    let advice: UsageAdvice
    let rows: Int
    let showAccount: (String) -> Void

    var radarSnapshot: ResetRadarSnapshot? = nil
    var showsCountdown = false
    var showRadar: () -> Void = {}

    var pricingSnapshot: PricingSnapshot? = nil
    var showsPricing = false
    var showPricing: () -> Void = {}

    var focusState: WorkSessionState = .init()
    var focusSettings: WorkSessionSettings = .default
    var showsFocus = false
    var toggleFocus: () -> Void = {}

    /// 视频算力区：数据仍是 `store.videoCompute` 那份只读快照，这里不触发任何请求。
    /// `videoRows` 由控制器与视图共用的来源算出，窗口高度与内容才不会错位；
    /// 传 0 就是旧的竖条布局，既有自检与快照不受影响。
    var videoPlatforms: [VideoPlatformReading] = []
    var videoRows: Int = 0
    var showVideo: () -> Void = {}

    var body: some View {
        // 三段分组：真实低余额（<30%）置顶 → 失败 / 未配置 → 其余按原顺序。
        // 再按行数截断：真正的告警永远不会被截掉，也不会被「未配 / 失败」挤下去。
        let visible = Array(EnergyPanelLayout.railOrderedReadings(readings).prefix(max(rows, 0)))
        VStack(spacing: 0) {
            // 竖条只有这条顶部区域参与窗口拖动；`PanelDragRegion` 是给
            // `PanelContentView.isHeaderDragPoint` 的命中标记，本身不接收事件。
            PanelDragMark()
                .frame(height: EnergyPanelLayout.railDragHeight)
                .background(PanelDragRegion())

            VStack(spacing: 0) {
                ForEach(Array(visible.enumerated()), id: \.element.id) { index, reading in
                    SideRailRow(
                        reading: reading,
                        isRecommended: advice.recommendedID == reading.id,
                        action: { showAccount(reading.id) }
                    )
                    .frame(height: EnergyPanelLayout.railRowHeight)
                    .overlay(alignment: .top) {
                        if index > 0 { separator }
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)

            videoSection
            pricingRow
            statusStrip
        }
    }

    /// 固定排在账户行之后、省钱灯行之前的视频算力区：一行标题 + 每平台一行积分。
    /// 这一区不参与自动隐藏与排序，也不管账户读数的任何状态。
    @ViewBuilder
    private var videoSection: some View {
        if videoRows > 0 {
            VStack(spacing: 0) {
                RailVideoHeader(action: showVideo)
                    .frame(height: EnergyPanelLayout.railVideoHeaderHeight)
                    .overlay(alignment: .top) { separator }
                ForEach(Array(videoPlatforms.prefix(videoRows))) { platform in
                    RailVideoRow(reading: platform, action: showVideo)
                        .frame(height: EnergyPanelLayout.railVideoRowHeight)
                        .overlay(alignment: .top) { separator }
                }
            }
            .frame(height: EnergyPanelLayout.railVideoHeight(videoRows), alignment: .top)
        }
    }

    /// 优惠单独一行，位于状态行上方。数据源与横条的省钱灯一致，
    /// 高度恒定 20pt，未开启时留空，窗口高度不随开关变化。
    private var pricingRow: some View {
        Group {
            if showsPricing, let pricingSnapshot {
                RailPricingRow(snapshot: pricingSnapshot, action: showPricing)
                    .overlay(alignment: .top) { separator }
            } else {
                Color.clear
            }
        }
        .frame(height: EnergyPanelLayout.railPricingHeight)
    }

    /// 与横条同一条降级规则，只是把可用宽度换成竖条自己的宽度。
    /// 优惠已独占一行，这里的项数只剩专注和倒计时，倒计时分到的宽度更大。
    private var statusStrip: some View {
        let presentation = EnergyPanelLayout.railStatusStripPresentation(for: statusItemCount)
        return HStack(spacing: 0) {
            if showsFocus {
                CompactFocusButton(state: focusState, settings: focusSettings,
                                   presentation: presentation, action: toggleFocus)
                    .frame(maxWidth: .infinity)
            }
            if showsCountdown {
                if showsFocus { verticalSeparator }
                CompactCountdownButton(snapshot: radarSnapshot, presentation: presentation,
                                       reservesTimeFirst: true, action: showRadar)
                    .frame(maxWidth: .infinity)
            }
        }
        .frame(height: EnergyPanelLayout.railStatusHeight)
        .overlay(alignment: .top) {
            if hasStatusContent { separator }
        }
    }

    private var statusItemCount: Int {
        var count = 0
        if showsFocus { count += 1 }
        if showsCountdown { count += 1 }
        return count
    }

    private var hasStatusContent: Bool {
        showsFocus || showsCountdown
    }

    private var verticalSeparator: some View {
        Rectangle()
            .fill(EnergyVisualStyle.hairline)
            .frame(width: 0.5, height: 11)
            .accessibilityHidden(true)
    }

    private var separator: some View {
        Rectangle()
            .fill(EnergyVisualStyle.hairline)
            .frame(height: 0.5)
            .padding(.horizontal, EnergyPanelLayout.railContentInset)
            .accessibilityHidden(true)
    }
}

/// 一行 26 pt：名称 + 数值。
/// 名称用尾部截断，WorkBuddy 与 WorkBuddy AI 在窄行里仍能区分。
private struct SideRailRow: View {
    let reading: BalanceReading
    let isRecommended: Bool
    let action: () -> Void
    @State private var hovered = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                // 每行不放账户图标或推荐星标：它们和名字重复，还会把名字挤成
                // "Work…dy AI"。窄行里名字才是识别依据，左边缘直接对齐内容边距。
                Text(reading.title)
                    .font(EnergyTypography.Mini.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .frame(maxWidth: .infinity, alignment: .leading)
                value
                    .frame(width: EnergyPanelLayout.railValueWidth, alignment: .trailing)
                    .layoutPriority(1)
            }
            .padding(.horizontal, EnergyPanelLayout.railContentInset)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            .background(
                hovered ? EnergyVisualStyle.hoverFill : Color.clear,
                in: RoundedRectangle(cornerRadius: 6, style: .continuous))
        }
        .background(CompactActionRegion(target: .account(reading.id)))
        .buttonStyle(EnergyPressStyle())
        .onHover { hovered = $0 }
        .animation(reduceMotion ? nil : EnergyVisualStyle.quickAnimation, value: hovered)
        .help(helpText)
        .accessibilityLabel("\(reading.title)账户详情")
        .accessibilityValue(accessibilityValue)
    }

    private var value: some View {
        HStack(alignment: .firstTextBaseline, spacing: 1) {
            if let prefix = CompactAccountCell.unitPrefix(for: reading) {
                Text(prefix)
                    .font(EnergyTypography.Mini.unit)
                    .foregroundStyle(.secondary)
            }
            switch statusValue {
            case .message(let text):
                // 失败 / 未配 / 加载中不用 17pt 数值字号：11pt 才装得下两个汉字，
                // 也避免把「—」误读成真实读数。颜色只用次要色：这些状态是「没结论」，
                // 不是低余额，1.5.19 把它们标成告警红只会让真正的 5% 淹没在红字里。
                Text(text)
                    .font(EnergyTypography.Mini.unit)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            case .number(let text):
                Text(text)
                    .font(EnergyTypography.Mini.value)
                    .foregroundStyle(isLow ? EnergyVisualStyle.railLowBalanceAccent : Color.primary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
            }
        }
    }

    /// 侧边条数值：WorkBuddy / WorkBuddy AI / 百度搭子的积分直接给完整数字
    /// （`1,729.7`，不缩写成 `1.7K`）；三态短词与其余账户仍走 `CompactAccountCell.railValue`
    /// 里的同一套规则，横条用的 `formattedValue(isDense: true)` 行为不变。
    private var statusValue: CompactAccountCell.RailValue {
        CompactAccountCell.railValue(for: reading)
    }

    /// 真实的低余额（<30%）才标红；失败 / 未配置是「没结论」，不标红也不再置顶。
    private var isLow: Bool {
        EnergyPanelLayout.railEmphasizesLowBalance(reading)
    }

    /// 竖条账户行不参与窗口拖动，拖动只从顶部拖拽条开始。
    ///
    /// 数值列只有 72 pt：`Mini.value` 下「1,729.7」实测 66 pt，再加 4 pt 余量就顶到
    /// 上限，一个「分」字（约 10 pt）会把积分读数挤到 `minimumScaleFactor` 甚至截断。
    /// 所以单位不放在视觉里，改在这里写明口径 —— 同一列里混着 `79%`、`¥15.9`、
    /// `1,729.7`、`50,130`，扫读时分不清哪个是百分比、哪个是钱、哪个是积分，
    /// 悬停一眼就能看清。`accessibilityValue` 与 `secondaryText` 走的是同一套单位。
    private var helpText: String {
        var parts: [String] = []
        if isRecommended { parts.append("推荐使用") }
        if let message = reading.stateMessage { parts.append(message) }
        let unit = CompactAccountCell.railValueDescription(for: reading)
        if !unit.isEmpty { parts.append(unit) }
        parts.append("单击打开\(reading.title)")
        return parts.joined(separator: "；")
    }

    private var accessibilityValue: String {
        switch reading.state {
        case .ok, .stale:
            let value = [reading.unitPrefix, reading.valueText, reading.unitSuffix].compactMap { $0 }.joined()
            return [isRecommended ? "推荐使用" : nil, value].compactMap { $0 }.joined(separator: "，")
        case .loading:
            return "正在读取"
        case .unconfigured(let message), .failed(let message):
            return message
        }
    }
}

/// 竖条的优惠行：与横条共用 DeepSeek 峰谷倒计时口径，独占一行显示
/// 图标 + DeepSeek + 时段 + 秒级倒计时，点击打开省钱灯页。
private struct RailPricingRow: View {
    let snapshot: PricingSnapshot
    let action: () -> Void
    @State private var hovered = false

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            Button(action: action) {
                HStack(spacing: 4) {
                    Image(systemName: PricingLightStyle.symbol(for: PricingPeriodCountdown.light(in: snapshot)))
                        .font(EnergyTypography.Icon.compact)
                        .foregroundStyle(PricingLightStyle.color(for: PricingPeriodCountdown.light(in: snapshot)))
                        .accessibilityHidden(true)
                    Text("DeepSeek")
                        .font(EnergyTypography.Mini.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                    Text(PricingPeriodCountdown.periodTitle(in: snapshot))
                        .font(EnergyTypography.Mini.label)
                        .foregroundStyle(PricingPeriodCountdown.periodColor(in: snapshot))
                        .fixedSize()
                    Text(PricingPeriodCountdown.text(in: snapshot, now: context.date))
                        .font(EnergyTypography.Mini.signal)
                        .foregroundStyle(.primary)
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                        .layoutPriority(1)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, EnergyPanelLayout.railContentInset)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                .contentShape(Rectangle())
                .background(hovered ? EnergyVisualStyle.hoverFill : .clear)
            }
            .buttonStyle(.plain)
            .onHover { hovered = $0 }
            .background(CompactActionRegion(target: .pricing))
            .help(PricingPeriodCountdown.help(in: snapshot, now: context.date))
            .accessibilityLabel("DeepSeek 时段倒计时，查看省钱灯")
            .accessibilityValue("DeepSeek \(PricingPeriodCountdown.periodTitle(in: snapshot)) \(PricingPeriodCountdown.text(in: snapshot, now: context.date))")
        }
    }
}

/// 视频算力区的标题行：图标 + 「视频算力」 + 右侧箭头，整行点击打开总览（视频卡在总览顶部）。
/// 16 pt 只够一行小字，所以不放数值；数值全在下面的平台行里。
private struct RailVideoHeader: View {
    let action: () -> Void
    @State private var hovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: "play.rectangle")
                    .font(EnergyTypography.Icon.tiny)
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
                Text("视频算力")
                    .font(EnergyTypography.Mini.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Spacer(minLength: 2)
                Image(systemName: "chevron.right")
                    .font(EnergyTypography.Icon.tiny)
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, EnergyPanelLayout.railContentInset)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            .background(hovered ? EnergyVisualStyle.hoverFill : Color.clear,
                        in: RoundedRectangle(cornerRadius: 5, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { hovered = $0 }
        .help("视频算力：LibTV 与小云雀的只读积分与到期信息，单击查看总览")
        .accessibilityLabel("视频算力，查看总览")
        .accessibilityAddTraits(.isButton)
    }
}

/// 一行 26 pt：短标题 + 完整积分（带千分位逗号，不做 K / M 缩写）。积分口径与总览页视频卡、
/// help 文案完全同源；数值列用视频行专用预算 `railVideoValueWidth`，账户行的名字与数值预算不受影响。
/// 缺数值一律留短词，不填 0；旧数据（stale）用次要色，避免读成实时数。
private struct RailVideoRow: View {
    let reading: VideoPlatformReading
    let action: () -> Void
    @State private var hovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Text(reading.railTitle)
                    .font(EnergyTypography.Mini.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .frame(maxWidth: .infinity, alignment: .leading)
                value
                    .frame(width: EnergyPanelLayout.railVideoValueWidth, alignment: .trailing)
                    .layoutPriority(1)
            }
            .padding(.horizontal, EnergyPanelLayout.railContentInset)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            .background(hovered ? EnergyVisualStyle.hoverFill : Color.clear,
                        in: RoundedRectangle(cornerRadius: 6, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { hovered = $0 }
        .help(reading.railHelpText)
        .accessibilityLabel("\(reading.railTitle) 视频算力")
        .accessibilityValue(reading.railAccessibilityValue)
    }

    private var value: some View {
        Group {
            if showsNumber {
                Text(reading.railValueText)
                    .font(EnergyTypography.Mini.value)
                    .foregroundStyle(isStale ? Color.secondary : Color.primary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
            } else {
                // 加载中 / 失败 / 未配：11pt 短词，不用 17pt 数值字号，
                // 免得「…」或「失败」被读成真实积分。
                Text(reading.railValueText)
                    .font(EnergyTypography.Mini.unit)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
    }

    private var showsNumber: Bool { reading.showsData }

    private var isStale: Bool {
        if case .stale = reading.state { return true }
        return false
    }
}
