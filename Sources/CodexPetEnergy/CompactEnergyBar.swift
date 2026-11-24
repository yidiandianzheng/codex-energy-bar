import SwiftUI

struct CompactEnergyBar: View {
    let readings: [BalanceReading]
    let advice: UsageAdvice
    let todayTokens: Int?
    let projectError: String?
    let showAccount: (String) -> Void
    let showAccounts: () -> Void
    let showProjects: () -> Void

    var radarSnapshot: ResetRadarSnapshot? = nil
    var radarLoading = false
    var showsCountdown = false
    var showRadar: () -> Void = {}

    var pricingSnapshot: PricingSnapshot? = nil
    var showsPricing = false
    var showPricing: () -> Void = {}

    var nightWatchMode: NightWatchMode = .dark
    var nightWatchActive = false
    var nightWatchConfirming = false
    var nightWatchConfirmRemaining = 0
    var nightWatchElapsed: String? = nil
    var nightWatchNotice: String? = nil
    var toggleNightWatch: () -> Void = {}

    var focusState: WorkSessionState = .init()
    var focusSettings: WorkSessionSettings = .default
    var showsFocus = false
    var toggleFocus: () -> Void = {}

    var body: some View {
        let visibleReadings = EnergyPanelLayout.visibleAccounts(readings)
        let hiddenAccounts = EnergyPanelLayout.hiddenAccountCount(for: readings.count)
        let visibleAdvice = Self.effectiveAdvice(for: readings, fallback: advice)
        let rows = stride(from: 0, to: visibleReadings.count, by: EnergyPanelLayout.compactAccountColumns).map {
            Array(visibleReadings[$0..<min($0 + EnergyPanelLayout.compactAccountColumns, visibleReadings.count)])
        }
        VStack(spacing: 0) {
            // 顶部一根居中的短横线，只做拖拽提示；按住面板任意位置都能拖动。
            PanelDragMark()
                .frame(height: EnergyPanelLayout.dragGrabberHeight)

            accountGrid(readings: visibleReadings, rows: rows, advice: visibleAdvice)
                .overlay {
                    if !visibleReadings.isEmpty {
                        columnSeparators(columns: EnergyPanelLayout.compactAccountColumns)
                    }
                }
                .padding(.horizontal, EnergyPanelLayout.contentInset - 4)
                .padding(.vertical, EnergyPanelLayout.compactGridVerticalPadding / 2)

            // Row 2: local recommendation + today's Token. 「其余 N 个」也在此行，
            // 点击整行进入总览，总览仍展示全部账户。
            HStack(spacing: 0) {
                CompactAdviceButton(advice: visibleAdvice, moreAccounts: hiddenAccounts, action: showAccounts)
                Rectangle().fill(EnergyVisualStyle.hairline)
                    .frame(width: 0.5, height: 11)
                    .accessibilityHidden(true)
                CompactTokenButton(todayTokens: todayTokens, error: projectError, action: showProjects)
                    .frame(width: 100)
            }
            .frame(height: EnergyPanelLayout.adviceRowHeight)
            .overlay(alignment: .top) { separator }

            statusStrip

            CompactRadarButton(snapshot: radarSnapshot, loading: radarLoading, action: showRadar)
                .frame(height: EnergyPanelLayout.radarRowHeight)
                .overlay(alignment: .top) { separator }

            CompactNightWatchButton(mode: nightWatchMode, isActive: nightWatchActive, isConfirming: nightWatchConfirming,
                confirmRemaining: nightWatchConfirmRemaining,
                elapsedText: nightWatchElapsed, notice: nightWatchNotice, action: toggleNightWatch)
                .frame(height: EnergyPanelLayout.nightWatchRowHeight)
                .overlay(alignment: .top) { separator }
        }
    }

    /// The Mini bar only renders the first twelve accounts. A recommendation that
    /// points at a hidden account is recomputed from the visible set so the
    /// strip never recommends an account the grid cannot show.
    static func effectiveAdvice(for readings: [BalanceReading], fallback: UsageAdvice,
                                now: Date = .now) -> UsageAdvice {
        let visible = EnergyPanelLayout.visibleAccounts(readings)
        let visibleIDs = Set(visible.map(\.id))
        let fallbackIsHidden = fallback.recommendedID.map { !visibleIDs.contains($0) } ?? false
        guard readings.count > visible.count || fallbackIsHidden else { return fallback }
        return AIUsageAdvisor.advise(readings: visible, now: now)
    }

    /// 固定列宽：内容再长也只能截断，不会挤动相邻列。
    private var accountColumnWidth: CGFloat {
        (EnergyPanelLayout.compactWidth - 2 * (EnergyPanelLayout.contentInset - 4))
            / CGFloat(EnergyPanelLayout.compactAccountColumns)
    }

    @ViewBuilder
    private func accountGrid(readings: [BalanceReading], rows: [[BalanceReading]], advice: UsageAdvice) -> some View {
        VStack(spacing: 0) {
            if readings.isEmpty {
                HStack(spacing: 0) {
                    Text("暂无可见账户，点建议查看总览")
                        .font(EnergyTypography.Mini.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(1)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 4)
                .frame(height: EnergyPanelLayout.compactAccountRowHeight)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("暂无可见账户")
            } else {
                ForEach(rows.indices, id: \.self) { rowIndex in
                    HStack(spacing: 0) {
                        ForEach(Array(rows[rowIndex].enumerated()), id: \.element.id) { _, reading in
                            CompactAccountCell(
                                reading: reading,
                                isRecommended: advice.recommendedID == reading.id,
                                target: .account(reading.id),
                                action: { showAccount(reading.id) }
                            )
                            .frame(width: accountColumnWidth, height: EnergyPanelLayout.compactAccountRowHeight)
                        }
                        if rows[rowIndex].count < EnergyPanelLayout.compactAccountColumns {
                            ForEach(0..<(EnergyPanelLayout.compactAccountColumns - rows[rowIndex].count), id: \.self) { _ in
                                Color.clear
                                    .frame(width: accountColumnWidth, height: EnergyPanelLayout.compactAccountRowHeight)
                            }
                        }
                    }
                    .frame(height: EnergyPanelLayout.compactAccountRowHeight)
                }
            }
        }
    }

    /// 专注、省钱灯、重置倒计时合并为一条固定 20pt 状态条。
    /// 开关其中任意几项只改变内容，Mini 高度保持不变。
    /// 形态由当前实际显示的项数决定：1 项保留完整文案，2 项图标 + 短文案，3 项只留图标，
    /// 避免把整行宽的胶囊和标签塞进 1/3 宽后被硬裁切。
    private var statusStrip: some View {
        let presentation = EnergyPanelLayout.statusStripPresentation(for: statusItemCount)
        return HStack(spacing: 0) {
            if showsFocus {
                CompactFocusButton(state: focusState, settings: focusSettings,
                                   presentation: presentation, action: toggleFocus)
                    .frame(maxWidth: .infinity)
            }
            if showsPricing, let pricingSnapshot {
                if showsFocus { verticalSeparator }
                CompactPricingButton(snapshot: pricingSnapshot, presentation: presentation, action: showPricing)
                    .frame(maxWidth: .infinity)
            }
            if showsCountdown {
                if showsFocus || (showsPricing && pricingSnapshot != nil) { verticalSeparator }
                CompactCountdownButton(snapshot: radarSnapshot, presentation: presentation, action: showRadar)
                    .frame(maxWidth: .infinity)
            }
        }
        .frame(height: EnergyPanelLayout.statusStripRowHeight)
        .overlay(alignment: .top) {
            if hasStatusContent { separator }
        }
    }

    private var statusItemCount: Int {
        var count = 0
        if showsFocus { count += 1 }
        if showsPricing, pricingSnapshot != nil { count += 1 }
        if showsCountdown { count += 1 }
        return count
    }

    /// 三项全关时状态条是空的，不该留一条孤立的分隔线；高度仍保持满额。
    private var hasStatusContent: Bool {
        showsFocus || (showsPricing && pricingSnapshot != nil) || showsCountdown
    }

    private var verticalSeparator: some View {
        Rectangle()
            .fill(EnergyVisualStyle.hairline)
            .frame(width: 0.5, height: 11)
            .accessibilityHidden(true)
    }

    /// 行与行之间的分隔线。内缩与内容对齐，否则线会比文字多伸出去一截。
    private var separator: some View {
        Rectangle()
            .fill(EnergyVisualStyle.hairline)
            .frame(height: 0.5)
            .padding(.horizontal, EnergyPanelLayout.contentInset)
            .accessibilityHidden(true)
    }

    /// 列分隔线贯通整块网格。
    /// 以前每条只有 34 pt，夹在 58 pt 的行里，三行下来就是六段碎线；
    /// 现在一次画到底，视觉上才是一条网格线。
    private func columnSeparators(columns: Int) -> some View {
        GeometryReader { geometry in
            ForEach(1..<max(columns, 2), id: \.self) { index in
                Rectangle()
                    .fill(EnergyVisualStyle.hairline)
                    .frame(width: 0.5)
                    .position(
                        x: geometry.size.width * CGFloat(index) / CGFloat(columns),
                        y: geometry.size.height / 2
                    )
            }
        }
        .padding(.vertical, 6)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
