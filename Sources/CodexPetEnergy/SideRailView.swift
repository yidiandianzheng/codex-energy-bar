import SwiftUI

/// 贴边竖条形态：每个可见账户占一行，宽度固定 168 pt。
///
/// 语义上仍是 `compact`——这里只是把三列网格换成竖排列表。
/// 窗口尺寸和贴边位置由 `EnergyPanelController` 决定，视图只负责渲染
/// 控制器算好的行数，保证窗口高度与内容永远一致。
struct SideRailView: View {
    let readings: [BalanceReading]
    let advice: UsageAdvice
    @AppStorage(APIBenefitSnapshot.storageKey) var apiBenefitData = Data()
    var codexResetRows: Int = 0
    let resetCreditViewportRows: Int
    let showsAPIBenefit: Bool
    /// 账户行下方的额度重置日期行数（按账户 id）。目前由 Antigravity 使用。
    var accountResetRows: [String: Int] = [:]
    let resetCredits: RateLimitResetCreditsSummary?
    let now: Date
    let showAccount: (String) -> Void

    var radarSnapshot: ResetRadarSnapshot? = nil
    /// Codex 下方的预测行：2 = 重置预测 / 福利预测各一行，1 = 合成一行双入口。
    /// 行数由 `EnergyPanelLayout.railContent` 按屏高算出，视图不再自行测量。
    var radarForecastRows: Int = 0
    var showsCountdown = false
    var showRadar: () -> Void = {}
    var showAG: () -> Void = {}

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
    var nightWatch: RailNightWatchRow? = nil

    var body: some View {
        VStack(spacing: 0) {
            // 竖条只有这条顶部区域参与窗口拖动；`PanelDragRegion` 是给
            // `PanelContentView.isHeaderDragPoint` 的命中标记，本身不接收事件。
            PanelDragMark()
                .frame(height: EnergyPanelLayout.railDragHeight)
                .background(PanelDragRegion())

            if !readings.contains(where: { $0.id == BalanceReading.codexID }) { antigravityAlert }
            VStack(spacing: 0) {
                ForEach(Array(readings.enumerated()), id: \.element.id) { index, reading in
                    SideRailRow(
                        reading: reading,
                        isRecommended: advice.recommendedID == reading.id,
                        action: { showAccount(reading.id) }
                    )
                    .frame(height: EnergyPanelLayout.railRowHeight)
                    .overlay(alignment: .top) {
                        if index > 0 { separator }
                    }
                    if reading.id == BalanceReading.codexID {
                        if inlineCountdown { forecastSection }
                        ForEach(reading.windows.prefix(codexResetRows)) { window in
                            codexResetRow(window, reading: reading)
                        }
                        if inlineCountdown && radarForecastRows >= 2 {
                            TimelineView(.periodic(from: .now, by: 60)) { context in
                                radarForecastRow(radarSnapshot?.bankedRewardRailForecast(now: context.date)
                                                 ?? missingForecast(.bankedReward))
                            }
                            .frame(height: EnergyPanelLayout.railForecastHeight)
                        } else if radarForecastRows > 0 && !inlineCountdown {
                            forecastSection
                        }
                        if resetCreditViewportRows > 0 { resetCreditSection(reading) }
                        if showsAPIBenefit { apiBenefitRow }
                        antigravityAlert
                    }
                    if let rows = accountResetRows[reading.id], rows > 0 {
                        ForEach(Array(reading.windows.filter { $0.resetAt != nil }.prefix(rows))) { window in
                            accountResetRow(window, reading: reading)
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)

            videoSection
            pricingRow
            if let nightWatch { nightWatch.overlay(alignment: .top) { separator } }
            statusStrip
        }
    }

    @ViewBuilder private var antigravityAlert: some View {
        if let label = radarSnapshot?.ag.label(now, alertsOnly: true) {
            Button(action: showAG) {
                Label("反重力 " + label, systemImage: "exclamationmark.triangle.fill")
                    .font(EnergyTypography.Mini.label).monospacedDigit()
                    .foregroundStyle(.white).lineLimit(1).minimumScaleFactor(0.8)
                    .frame(maxWidth: .infinity).frame(height: EnergyPanelLayout.railStatusHeight)
                    .background(RoundedRectangle(cornerRadius: 5).fill(EnergyVisualStyle.railLowBalanceAccent))
            }.buttonStyle(.plain).background(CompactActionRegion(target: .antigravityRadar))
                .help("反重力全局重置概率超过 80%，查看预测与个人额度")
        }
    }

    private func codexResetRow(_ window: BalanceWindowReading, reading: BalanceReading) -> some View {
        let title = window.title.replacingOccurrences(of: "账户 · ", with: "") + "重置"
        let date = window.resetAt.map { EnergyLogic.statusBarResetDateText($0) } ?? "未提供"
        let value: String
        switch reading.state {
        case .ok: value = date
        default: value = window.resetAt == nil ? date : "上次 \(date)"
        }
        return Button { showAccount(reading.id) } label: {
            HStack(spacing: 2) {
                Text(title)
                Spacer(minLength: 1)
                Text(value).monospacedDigit().layoutPriority(1)
            }
            .font(EnergyTypography.Mini.unit)
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .minimumScaleFactor(0.85)
            .padding(.horizontal, EnergyPanelLayout.railContentInset)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(EnergyPressStyle())
        .frame(height: EnergyPanelLayout.railDateHeight)
        .background(CompactActionRegion(target: .account(reading.id)))
        .help("Codex \(title) · \(value)")
        .accessibilityLabel("Codex \(title)")
        .accessibilityValue(value)
    }

    // 有预告时用第一条预测行承载倒计时。短屏没有预测行时仍由底栏兜底。
    private var inlineCountdown: Bool { showsCountdown && radarForecastRows > 0 }
    private var footerCountdown: Bool { showsCountdown && !inlineCountdown }

    private var forecastSection: some View {
        TimelineView(.periodic(from: .now, by: inlineCountdown || radarSnapshot?.alert(now: .now) != nil ? 1 : 60)) { context in
            let forecast = radarSnapshot?.publicResetRailForecast(now: context.date) ?? missingForecast(.publicReset)
            if inlineCountdown {
                radarForecastRow(timedForecast(forecast, at: context.date))
            } else {
                let reward = radarSnapshot?.bankedRewardRailForecast(now: context.date) ?? missingForecast(.bankedReward)
                if radarForecastRows >= 2 {
                    VStack(spacing: 0) {
                        radarForecastRow(forecast)
                        radarForecastRow(reward)
                    }
                } else {
                    radarCombinedForecastRow(forecast, reward)
                }
            }
        }
        .frame(height: CGFloat(inlineCountdown ? 1 : min(radarForecastRows, EnergyPanelLayout.railForecastMaxRows))
                * EnergyPanelLayout.railForecastHeight)
    }

    private func timedForecast(_ forecast: ResetRadarSnapshot.RailForecast, at date: Date)
        -> ResetRadarSnapshot.RailForecast {
        guard let snapshot = radarSnapshot, let remaining = snapshot.countdownValue(now: date) else { return forecast }
        let percent = forecast.alert ? snapshot.alertPercentText(now: date) : snapshot.probability(now: date).map { "\($0)%" }
        let value = [percent, remaining].compactMap { $0 }.joined(separator: "  ")
        return .init(kind: .publicReset, value: value, compactValue: forecast.compactValue,
                     detail: forecast.detail + " · " + snapshot.countdownLabel(now: date) + " " + remaining,
                     alert: forecast.alert, alertText: value)
    }

    private func missingForecast(_ kind: ResetRadarSnapshot.RailForecast.Kind)
        -> ResetRadarSnapshot.RailForecast {
        ResetRadarSnapshot.RailForecast(
            kind: kind, value: "待同步", compactValue: "待同步",
            detail: (kind == .publicReset ? "公共额度重置" : "重置卡福利") + " · 等待首次同步")
    }

    private func radarForecastRow(_ forecast: ResetRadarSnapshot.RailForecast) -> some View {
        Button { showRadar() } label: {
            HStack(spacing: 2) {
                if forecast.alert {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(EnergyTypography.Icon.tiny)
                        .accessibilityHidden(true)
                }
                Text(forecast.kind.rawValue)
                Spacer(minLength: 1)
                Text(forecast.alert ? (forecast.alertText ?? forecast.value) : forecast.value)
                    .monospacedDigit().layoutPriority(1)
                    .fontWeight(forecast.alert ? .bold : .regular)
            }
            .font(EnergyTypography.Mini.unit)
            .foregroundStyle(forecast.alert ? Color.white : Color.secondary)
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .padding(.horizontal, EnergyPanelLayout.railContentInset)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background {
                if forecast.alert {
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .fill(EnergyVisualStyle.railLowBalanceAccent)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(EnergyPressStyle())
        .frame(height: EnergyPanelLayout.railForecastHeight)
        .background(CompactActionRegion(target: .radar))
        .help(forecast.detail)
        .accessibilityLabel(forecast.kind.rawValue + (forecast.alert ? "提醒，" : "，") + "查看重置雷达")
        .accessibilityValue(forecast.detail)
    }

    /// 屏高只够一行时，把两个入口合成一行；完整时间、来源与数据状态仍放在 help / 无障碍里。
    private func radarCombinedForecastRow(_ publicReset: ResetRadarSnapshot.RailForecast,
                                          _ bankedReward: ResetRadarSnapshot.RailForecast) -> some View {
        let detail = publicReset.detail + "；" + bankedReward.detail
        return Button { showRadar() } label: {
            HStack(spacing: 4) {
                if publicReset.alert {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(EnergyTypography.Icon.tiny)
                        .accessibilityHidden(true)
                    Text("重置")
                        .font(EnergyTypography.Mini.caption)
                    Text(publicReset.alertText ?? publicReset.compactValue)
                        .font(EnergyTypography.Mini.unit)
                        .monospacedDigit().layoutPriority(1)
                        .fontWeight(.bold)
                    Spacer(minLength: 0)
                } else {
                    Text("重置")
                        .font(EnergyTypography.Mini.caption)
                        .foregroundStyle(.secondary)
                    Text(publicReset.compactValue)
                        .font(EnergyTypography.Mini.unit)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                    Text("·")
                        .font(EnergyTypography.Mini.caption)
                        .foregroundStyle(.secondary)
                    Text("福利")
                        .font(EnergyTypography.Mini.caption)
                        .foregroundStyle(.secondary)
                    Text(bankedReward.compactValue)
                        .font(EnergyTypography.Mini.unit)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                    Spacer(minLength: 0)
                }
            }
            .foregroundStyle(publicReset.alert ? Color.white : Color.secondary)
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .padding(.horizontal, EnergyPanelLayout.railContentInset)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .background {
                if publicReset.alert {
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .fill(EnergyVisualStyle.railLowBalanceAccent)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(EnergyPressStyle())
        .frame(height: EnergyPanelLayout.railForecastHeight)
        .background(CompactActionRegion(target: .radar))
        .help(detail)
        .accessibilityLabel(publicReset.alert ? "重置概率提醒，查看重置雷达" : "重置预测与福利预测，查看重置雷达")
        .accessibilityValue(detail)
    }

    /// 通用账户额度重置行（Antigravity）：左侧窗口名，右侧「剩余% · 重置时间」。
    /// 时间用北京时间，和账户页里的「恢复」口径一致。
    private func accountResetRow(_ window: BalanceWindowReading, reading: BalanceReading) -> some View {
        let label = Self.resetRowLabel(window)
        let date = window.resetAt.map { Self.resetRowDate($0) } ?? "未提供"
        let value = "\(window.remainingPercent)% · \(date)"
        return Button { showAccount(reading.id) } label: {
            HStack(spacing: 2) {
                Text(label)
                Spacer(minLength: 1)
                Text(value).monospacedDigit().layoutPriority(1)
                    .foregroundStyle(CreditAlert.lowPercent(window.remainingPercent)
                                     ? EnergyVisualStyle.railLowBalanceAccent : Color.secondary)
            }
            .font(EnergyTypography.Mini.unit)
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .padding(.horizontal, EnergyPanelLayout.railContentInset)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(EnergyPressStyle())
        .frame(height: EnergyPanelLayout.railDateHeight)
        .background(CompactActionRegion(target: .account(reading.id)))
        .help("\(reading.title) \(label) · 剩余 \(window.remainingPercent)% · \(date) 重置（北京时间）")
        .accessibilityLabel("\(reading.title) \(label)重置时间")
        .accessibilityValue("剩余 \(window.remainingPercent)%，\(date) 重置")
    }

    private static func resetRowLabel(_ window: BalanceWindowReading) -> String {
        if let mins = window.durationMins, mins > 0 {
            if mins >= 24 * 60 { return "周额度" }
            if mins % 60 == 0 { return "\(max(1, mins / 60)) 小时额度" }
        }
        return window.title.replacingOccurrences(of: "剩余额度", with: "")
    }

    private static let resetRowFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.timeZone = TimeZone(identifier: "Asia/Shanghai")
        formatter.dateFormat = "MM/dd HH:mm"
        return formatter
    }()

    private static func resetRowDate(_ date: Date) -> String {
        resetRowFormatter.string(from: date)
    }

    @ViewBuilder
    private func resetCreditSection(_ codex: BalanceReading) -> some View {        let cards = ResetCreditRailCards(summary: resetCredits, now: now)
        if cards.count > resetCreditViewportRows {
            ScrollView(.vertical) {
                LazyVStack(spacing: 0) {
                    ForEach(0..<cards.count, id: \.self) { index in
                        resetCreditRow(codex, cards: cards, index: index)
                    }
                }
            }
            .frame(height: CGFloat(resetCreditViewportRows) * EnergyPanelLayout.railResetCreditHeight)
            .background(CompactActionRegion(target: .account(codex.id)))
        } else {
            ForEach(0..<cards.count, id: \.self) { index in
                resetCreditRow(codex, cards: cards, index: index)
                    .background(CompactActionRegion(target: .account(codex.id)))
            }
        }
    }

    private func resetCreditRow(_ codex: BalanceReading, cards: ResetCreditRailCards, index: Int) -> some View {
        let info = cards.info(at: index)
        let title = (resetCredits?.availableCount ?? 0) > 0 ? "重置卡 \(index + 1)/\(cards.count)" : "重置卡"
        let lastKnown: Bool
        switch codex.state {
        case .ok: lastKnown = false
        default: lastKnown = resetCredits != nil
        }
        let urgent = info.urgent && !lastKnown
        let value = (lastKnown ? "上次 " : "") + info.text
        let detail = (lastKnown ? "上次读取。" : "") + (urgent ? "24 小时内到期。" : "") + info.detail
        return Button { showAccount(codex.id) } label: {
            HStack(spacing: 3) {
                Image(systemName: urgent ? "exclamationmark.triangle.fill" : "ticket")
                    .font(EnergyTypography.Icon.tiny)
                Text(title).font(EnergyTypography.Mini.caption)
                Spacer(minLength: 1)
                Text(value).font(urgent ? EnergyTypography.Mini.unit.weight(.semibold) : EnergyTypography.Mini.unit)
                    .monospacedDigit().layoutPriority(1)

            }
            .lineLimit(1)
            .minimumScaleFactor(0.85)
            .foregroundStyle(urgent ? EnergyVisualStyle.railLowBalanceAccent : Color.secondary)
            .padding(.horizontal, EnergyPanelLayout.railContentInset)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
        }
        .frame(height: EnergyPanelLayout.railResetCreditHeight)
        .buttonStyle(EnergyPressStyle())
        .help(detail + "单击打开 Codex 账户详情。")
        .accessibilityLabel("Codex " + title)
        .accessibilityValue(detail)
    }

    private var apiBenefitRow: some View {
        let snapshot = APIBenefitSnapshot.load(from: apiBenefitData)
        let monthly = snapshot?.monthlyRailText ?? "待登记"
        let balance = snapshot?.balanceRailText(at: now)
        return Button { showAccount(BalanceReading.codexID) } label: {
            HStack(spacing: 3) {
                Image(systemName: "creditcard").font(EnergyTypography.Icon.tiny)
                Text("API 权益").font(EnergyTypography.Mini.caption)
                Spacer(minLength: 1)
                VStack(alignment: .trailing, spacing: 0) {
                    Text(monthly)
                    if let balance { Text(balance) }
                }
                .font(EnergyTypography.Mini.unit)
                .monospacedDigit()
                .minimumScaleFactor(0.75)
            }
            .lineLimit(1)
            .foregroundStyle(.secondary)
            .padding(.horizontal, EnergyPanelLayout.railContentInset)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
        }
        .frame(height: EnergyPanelLayout.railAPIBenefitHeight)
        .background(CompactActionRegion(target: .account(BalanceReading.codexID)))
        .buttonStyle(EnergyPressStyle())
        .help(([snapshot?.organization, monthly, balance].compactMap { $0 } + ["点击查看 Codex 账户详情"]).joined(separator: " · "))
        .accessibilityLabel("Codex API 订阅权益")
        .accessibilityValue([monthly, balance].compactMap { $0 }.joined(separator: "，"))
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
                        .frame(height: EnergyPanelLayout.railVideoRowHeight + CGFloat(platform.railDateLines.count) * EnergyPanelLayout.railDateHeight)
                        .overlay(alignment: .top) { separator }
                }
            }
            .frame(height: EnergyPanelLayout.railVideoHeight(videoRows, dateRows: videoPlatforms.prefix(videoRows).reduce(0) { $0 + $1.railDateLines.count }), alignment: .top)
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
            if let alert = fallbackRadarAlert {
                radarAlertChip(alert, presentation: presentation)
                    .frame(maxWidth: .infinity)
            }
            if showsFocus {
                if fallbackRadarAlert != nil { verticalSeparator }
                CompactFocusButton(state: focusState, settings: focusSettings,
                                   presentation: presentation, action: toggleFocus)
                    .frame(maxWidth: .infinity)
            }
            if footerCountdown {
                if showsFocus || fallbackRadarAlert != nil { verticalSeparator }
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

    /// 预测行因屏高不足被砍掉时，状态条兜底显示同一条高概率提醒，避免被账户行挤没。
    private var fallbackRadarAlert: ResetRadarSnapshot.ResetAlert? {
        guard radarForecastRows == 0 else { return nil }
        return radarSnapshot?.alert(now: now)
    }

    private func radarAlertChip(_ alert: ResetRadarSnapshot.ResetAlert,
                                presentation: EnergyPanelLayout.StatusStripItemStyle) -> some View {
        Button { showRadar() } label: {
            HStack(spacing: 3) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(EnergyTypography.Icon.tiny)
                    .accessibilityHidden(true)
                Text(radarSnapshot?.alertPercentText(now: now) ?? "")
                    .font(EnergyTypography.Mini.signal)
                    .monospacedDigit().fixedSize()
                if presentation == .full {
                    Text("重置提醒").font(EnergyTypography.Mini.caption)
                }
                Spacer(minLength: 0)
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 6)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(RoundedRectangle(cornerRadius: 5, style: .continuous)
                .fill(EnergyVisualStyle.railLowBalanceAccent))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .background(CompactActionRegion(target: .radar))
        .help("重置概率超过 80%，单击查看重置雷达。实际到账以账户额度为准。")
        .accessibilityLabel("重置概率提醒，查看重置雷达")
        .accessibilityValue(radarSnapshot?.alertPercentText(now: now) ?? "")
    }

    private var statusItemCount: Int {
        var count = 0
        if fallbackRadarAlert != nil { count += 1 }
        if showsFocus { count += 1 }
        if footerCountdown { count += 1 }
        return count
    }

    private var hasStatusContent: Bool {
        fallbackRadarAlert != nil || showsFocus || footerCountdown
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
            HStack(spacing: isStale ? 1 : 6) {
                // 每行不放账户图标或推荐星标：它们和名字重复，还会把名字挤成
                // "Work…dy AI"。窄行里名字才是识别依据，左边缘直接对齐内容边距。
                Text(reading.title)
                    .font(EnergyTypography.Mini.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if isStale {
                    Image(systemName: "clock")
                        .font(EnergyTypography.Icon.tiny)
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                }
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
                // 状态短词用 11pt，给数值列留出显示空间，
                // 也避免把「—」误读成真实读数。颜色只用次要色：这些状态是「没结论」，
                // 读数可用时才判断是否需要余额提醒。
                Text(text)
                    .font(EnergyTypography.Mini.unit)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            case .number(let text):
                Text(text)
                    .font(EnergyTypography.Mini.value)
                    .foregroundStyle(isLow ? EnergyVisualStyle.railLowBalanceAccent : Color.primary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
        }
    }

    /// 侧边条数值：WorkBuddy / WorkBuddy AI / 百度搭子的积分直接给完整数字
    /// （`1,729.7`，不缩写成 `1.7K`）；三态短词与其余账户仍走 `CompactAccountCell.railValue`
    /// 里的同一套规则，横条用的 `formattedValue(isDense: true)` 行为不变。
    private var statusValue: CompactAccountCell.RailValue {
        CompactAccountCell.railValue(for: reading)
    }

    /// 按账户的余额单位判断是否标红。
    private var isLow: Bool {
        EnergyPanelLayout.railEmphasizesLowBalance(reading)
    }

    private var isStale: Bool {
        if case .stale = reading.state { return true }
        return false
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
        if isStale { parts.append("旧数据") }
        if let message = reading.stateMessage { parts.append(message) }
        let unit = CompactAccountCell.railValueDescription(for: reading)
        if !unit.isEmpty { parts.append(unit) }
        if let hint = reading.balanceAlertHelp { parts.append(hint) }
        parts.append("单击打开\(reading.title)")
        return parts.joined(separator: "；")
    }

    private var accessibilityValue: String {
        switch reading.state {
        case .ok:
            let value = [reading.unitPrefix, reading.valueText, reading.unitSuffix].compactMap { $0 }.joined()
            return [isRecommended ? "推荐使用" : nil, value].compactMap { $0 }.joined(separator: "，")
        case .stale(let message):
            let value = [reading.unitPrefix, reading.valueText, reading.unitSuffix].compactMap { $0 }.joined()
            return "旧数据，\(value)，\(message)"
        case .loading:
            return "正在读取"
        case .unconfigured(let message), .failed(let message):
            return message
        }
    }
}

/// 竖条的优惠行：与横条共用 DeepSeek 峰谷倒计时口径，独占一行显示
/// DeepSeek + 时段 + 秒级倒计时，点击打开省钱灯页。
/// 这一行不再放彩色灯点：竖条其余行都是单色文字，绿点会跳成唯一的高饱和色块。
private struct RailPricingRow: View {
    let snapshot: PricingSnapshot
    let action: () -> Void
    @State private var hovered = false

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            Button(action: action) {
                HStack(spacing: 4) {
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
        .help("视频算力：LibTV、小云雀与新片场 AIGC 的只读积分信息，单击查看总览")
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
            VStack(alignment: .leading, spacing: 0) {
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
                .frame(height: EnergyPanelLayout.railVideoRowHeight)
                ForEach(reading.railDateLines, id: \.self) { line in
                    Text(line)
                        .font(EnergyTypography.Mini.unit)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                        .frame(height: EnergyPanelLayout.railDateHeight)
                }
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
                    .foregroundStyle(reading.hasLowPoints()
                                     ? EnergyVisualStyle.railLowBalanceAccent
                                     : (isStale ? Color.secondary : Color.primary))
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

/// 侧栏左侧打开方式菜单，右侧独立确认开关，两个区域不共享点击动作。
private struct RailSleepCountdown: View {
    let deadline: Date
    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let seconds = max(0, Int(ceil(deadline.timeIntervalSince(context.date))))
            let remaining = seconds >= 3600
                ? String(format: "%d:%02d:%02d", seconds / 3600, seconds / 60 % 60, seconds % 60)
                : String(format: "%02d:%02d", seconds / 60, seconds % 60)
            Text("眠 " + remaining).monospacedDigit()
                .accessibilityLabel("距离 Mac 休眠还有 " + remaining)
        }
        .help("Mac 将在" + deadline.formatted(date: .abbreviated, time: .shortened) + "休眠，届时结束待命并暂停本机任务。")
    }
}

struct RailNightWatchRow: View {
    let mode: NightWatchMode
    let isActive: Bool
    let confirmRemaining: Int
    let status: String?
    var sleepDeadline: Date? = nil
    var sleepProblem: String? = nil
    let chooseMode: () -> Void
    let toggle: () -> Void
    @State private var hoveringMode = false
    @State private var hoveringToggle = false

    private var actionTitle: String { isActive ? "关闭" : "开启" }
    private var confirming: Bool { confirmRemaining > 0 }

    var body: some View {
        HStack(spacing: 4) {
            Button(action: chooseMode) {
                HStack(spacing: 3) {
                    Image(systemName: isActive ? "moon.fill" : "moon")
                        .foregroundStyle(isActive ? Color.accentColor : Color.secondary)
                    if let sleepDeadline {
                        RailSleepCountdown(deadline: sleepDeadline)
                    } else if sleepProblem != nil {
                        Text("休眠未执行")
                    } else {
                        Text("AI 24h 待命")
                        Spacer(minLength: 0)
                        Text(mode == .visible ? "可视" : "熄屏").fontWeight(.medium)
                    }
                    Image(systemName: "chevron.down").font(EnergyTypography.Reminder.indicator)
                }
                .foregroundStyle(hoveringMode || isActive ? Color.primary : Color.secondary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(Rectangle())
            }
            .onHover { hoveringMode = $0 }
            .background(CompactActionRegion(target: .nightWatchMode))
            .accessibilityLabel("待命方式与定时休眠")
            .accessibilityValue(sleepProblem ?? sleepDeadline.map { mode.title + "，休眠时间 " + $0.formatted() } ?? mode.title)
            .help([sleepProblem, status, "当前" + mode.title + "，点击切换待命方式、设置或取消定时休眠。右侧开关仅控制 AI 待命。"]
                .compactMap { $0 }.joined(separator: " · "))

            Button(action: toggle) {
                Text(confirming ? "确认 \(confirmRemaining)" : actionTitle)
                    .monospacedDigit()
                    .fontWeight(.medium)
                    .foregroundStyle(confirming || isActive ? Color.accentColor : Color.primary)
                    .frame(width: 38, height: 17)
                    .background(Capsule().fill(hoveringToggle || confirming ? EnergyVisualStyle.hoverFill : .clear))
                    .overlay(Capsule().stroke(EnergyVisualStyle.statusChipStroke, lineWidth: 0.5))
                    .frame(maxHeight: .infinity)
                    .contentShape(Rectangle())
            }
            .onHover { hoveringToggle = $0 }
            .background(CompactActionRegion(target: .nightWatch))
            .accessibilityLabel(actionTitle + " AI 24小时待命")
            .accessibilityValue(confirming ? "再次点击确认，\(confirmRemaining) 秒后取消" : (isActive ? "已开启" : "已关闭"))
            .help("3 秒内点击两次" + actionTitle + " AI 24小时待命。当前" + mode.title + "。")
        }
        .buttonStyle(.plain)
        .font(EnergyTypography.Mini.caption)
        .lineLimit(1)
        .minimumScaleFactor(0.9)
        .padding(.horizontal, EnergyPanelLayout.railContentInset)
        .frame(height: EnergyPanelLayout.railNightWatchHeight)
    }
}

/// 仅用完整侧栏的账户和视频数据。余额区域展开侧栏，预告和概率各自进入对应雷达。
struct RailGlanceView: View {
    var finalCountdown: Bool = false
    let readings: [BalanceReading]
    let videos: [VideoPlatformReading]
    let focus: WorkSessionState
    let settings: WorkSessionSettings
    let standby: NightWatchMode?
    var sleepDeadline: Date? = nil
    var sleepProblem: String? = nil
    let expand: () -> Void
    /// 76 pt 超 Mini 里没有预测行；高概率提醒用独立一行红底显示，点击仍走雷达页。
    var radarSnapshot: ResetRadarSnapshot? = nil
    var showRadar: () -> Void = {}
    var showAG: () -> Void = {}

    private struct Metric {
        let title: String
        let text: String
        let stale: Bool
        let low: Bool
        let numeric: Bool

        init(_ account: BalanceReading) {
            title = account.title
            if case .stale = account.state { stale = true } else { stale = false }
            low = EnergyPanelLayout.railEmphasizesLowBalance(account)
            switch CompactAccountCell.railValue(for: account) {
            case .number(let value):
                text = (CompactAccountCell.unitPrefix(for: account) ?? "") + value
                numeric = true
            case .message(let message):
                text = message
                numeric = false
            }
        }

        init(_ video: VideoPlatformReading) {
            title = video.railTitle
            text = video.railValueText
            if case .stale = video.state { stale = true } else { stale = false }
            numeric = video.showsData
            low = !stale && numeric && video.hasLowPoints()
        }
    }

    var body: some View {
        let codex = readings.first { $0.id == BalanceReading.codexID }
        let metrics = readings.filter { $0.id != BalanceReading.codexID }.map(Metric.init) + videos.map(Metric.init)
        VStack(spacing: 0) {
            PanelDragMark()
                .frame(height: EnergyPanelLayout.railDragHeight)
                .background(PanelDragRegion())
            // 额度和预告保持同组。独立处理展开手势，避免点倒计时时同时展开侧栏。
            if let codex {
                metricCell(Metric(codex), showRemaining: codex.percent != nil)
                    .frame(height: EnergyPanelLayout.glanceRowHeight)
                    .contentShape(Rectangle())
                    .onTapGesture(perform: expand)
                    .accessibilityAddTraits(.isButton)
                    .accessibilityAction { expand() }
            }
            glanceRadarAlert
            VStack(spacing: 0) {
                ForEach(Array(metrics.enumerated()), id: \.offset) { row, metric in
                    metricCell(metric)
                        .overlay(alignment: .top) {
                            if row > 0 || codex != nil { Divider().padding(.horizontal, 8) }
                        }
                }
                if focus.isActive {
                    TimelineView(.periodic(from: .now, by: 1)) { context in
                        HStack(spacing: 3) {
                            Text(focus.isPaused ? "暂停" : (focus.phase == .resting ? "休息" : (focus.isDeferred ? "稍后" : "专注")))
                            Text(focus.remainingText(now: context.date, settings: settings))
                                .monospacedDigit().fontWeight(.semibold)
                        }
                        .font(EnergyTypography.Mini.caption)
                        .lineLimit(1).minimumScaleFactor(0.8)
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: EnergyPanelLayout.railStatusHeight)
                    .overlay(alignment: .top) { Divider().padding(.horizontal, 8) }
                }
                if sleepDeadline != nil || sleepProblem != nil || standby != nil {
                    Group {
                        if let sleepDeadline { RailSleepCountdown(deadline: sleepDeadline) }
                        else if let sleepProblem { Text("休眠未执行").help(sleepProblem) }
                        else if let standby { Label(standby.title, systemImage: "moon.fill") }
                    }
                        .font(EnergyTypography.Mini.caption)
                        .lineLimit(1).minimumScaleFactor(0.85)
                        .frame(maxWidth: .infinity)
                        .frame(height: EnergyPanelLayout.railStatusHeight)
                        .overlay(alignment: .top) { Divider().padding(.horizontal, 8) }
                }
            }
            .padding(.bottom, EnergyPanelLayout.glanceBottomInset)
            .contentShape(Rectangle())
            .onTapGesture(perform: expand)
            .accessibilityElement(children: .contain)
            .accessibilityLabel("超 Mini，展开完整侧栏")
            .accessibilityAction { expand() }
        }
    }

    // 每个平台单独保留一行，双高时两个入口都能点。
    private var glanceRadarAlert: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            VStack(spacing: 0) {
                if finalCountdown, let snapshot = radarSnapshot,
                   let target = snapshot.countdownTarget(now: context.date), target > context.date {
                    Button(action: showRadar) {
                        HStack(spacing: 2) {
                            Image(systemName: "timer").font(EnergyTypography.Reminder.timerIcon)
                            Text(ResetRadarSnapshot.remainingTime(until: target, now: context.date))
                                .font(EnergyTypography.Reminder.countdown).monospacedDigit()
                        }
                            .lineLimit(1).minimumScaleFactor(0.78)
                            .frame(maxWidth: .infinity).frame(height: EnergyPanelLayout.railStatusHeight - 1)
                            .background(RoundedRectangle(cornerRadius: 5).fill(EnergyVisualStyle.reminderAccent.opacity(0.24)))
                    }
                    .buttonStyle(.plain).padding(.horizontal, 3)
                    .frame(height: EnergyPanelLayout.railStatusHeight)
                    .accessibilityLabel("Codex 预告倒计时")
                    .accessibilityValue(snapshot.countdownValue(now: context.date) ?? "")
                    .help("距离 Codex 全局重置预告截止，到账以账户为准")
                }
                if let value = radarSnapshot?.alertPercentText(now: context.date) {
                    probabilityButton("重置预测 " + value, platform: "Codex", action: showRadar)
                }
                if let label = radarSnapshot?.ag.label(context.date, alertsOnly: true) {
                    probabilityButton("反 " + label, platform: "反重力", action: showAG)
                }
            }
        }
    }

    private func probabilityButton(_ text: String, platform: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(text)
                .font(EnergyTypography.Reminder.value).monospacedDigit()
                .lineLimit(1).minimumScaleFactor(0.75)
                .foregroundStyle(.white).padding(.horizontal, 2)
                .frame(maxWidth: .infinity).frame(height: EnergyPanelLayout.railStatusHeight - 1)
                .background(RoundedRectangle(cornerRadius: 5).fill(EnergyVisualStyle.railLowBalanceAccent))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(platform + "全局重置概率超过 80%，点击查看详情")
        .accessibilityLabel(platform + "重置概率提醒")
        .accessibilityValue(text)
        .frame(height: EnergyPanelLayout.railStatusHeight).padding(.horizontal, 3)
    }

    private func metricCell(_ metric: Metric, showRemaining: Bool = false) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 2) {
                Text(metric.title).lineLimit(1).minimumScaleFactor(0.8)
                if metric.stale { Text("旧").font(EnergyTypography.Reminder.indicator).fixedSize() }
            }
            .font(EnergyTypography.Mini.caption)
            .foregroundStyle(.secondary)
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                if showRemaining && metric.numeric {
                    Text("剩余").font(EnergyTypography.Reminder.label).foregroundStyle(.secondary)
                }
                Text(metric.text)
                    .font(metric.numeric ? EnergyTypography.Reminder.metric : EnergyTypography.Reminder.shortMetric)
                    .monospacedDigit()
                    .foregroundStyle(metric.stale || !metric.numeric ? Color.secondary :
                        (metric.low ? EnergyVisualStyle.railLowBalanceAccent : Color.primary))
            }
            .lineLimit(1).minimumScaleFactor(0.7)
        }
        .padding(.horizontal, 4)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .combine)
    }
}
