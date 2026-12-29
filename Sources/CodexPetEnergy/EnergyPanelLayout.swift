import CoreGraphics
import Foundation

/// Mini 的两种形态。语义上都属于 `compact`：形态只决定竖排还是横排，
/// 不新增 `EnergyPanelMode`，页面切换、CLI 白名单和页签映射保持不变。
enum CompactPanelForm: String, CaseIterable, Identifiable {
    case bar
    case rail

    static let `default` = CompactPanelForm.bar
    static let defaultsKey = "energy-panel-form"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .bar: "横条"
        case .rail: "侧边条"
        }
    }

    static func load(defaults: UserDefaults = .standard) -> CompactPanelForm {
        guard let raw = defaults.string(forKey: defaultsKey), let form = CompactPanelForm(rawValue: raw) else {
            return .default
        }
        return form
    }

    func save(defaults: UserDefaults = .standard) {
        defaults.set(rawValue, forKey: Self.defaultsKey)
    }
}

enum RailIdleDelay: Int, CaseIterable {
    case five = 5, ten = 10, thirty = 30, never = 0
    static let key = "energy-rail-idle-delay"
    static func load(from defaults: UserDefaults) -> Self {
        guard let seconds = defaults.object(forKey: key) as? Int else { return .five }
        return Self(rawValue: seconds) ?? .five
    }
    var title: String { self == .never ? "不自动收起" : "\(rawValue) 秒" }
}

enum EnergyPanelLayout {
    /// Expanded dashboard. Every tab scrolls as a whole page, so this is the
    /// visible viewport rather than a content height: 540 pt keeps the account
    /// summary plus two or three project rows above the fold on the usage tab.
    static let expandedSize = CGSize(width: 420, height: 540)
    /// Account cells sit in a three-column grid so the twelve visible accounts
    /// (four rows) never squeeze their titles. 296 pt gives each column ~98 pt,
    /// which still holds "1989.6" at the 17 pt headline without shrinking.
    static let compactWidth: CGFloat = 296
    /// Mini 条最多展示 4 行 × 3 列；第 13 个账户起退出网格，只在总览里出现。
    static let compactAccountColumns = 3
    static let compactMaxAccountRows = 4
    static let compactVisibleAccountLimit = compactAccountColumns * compactMaxAccountRows
    /// 旧的分行高度：专注 / 省钱灯 / 倒计时现在合并进状态条，
    /// 这三个常量仅保留给既有调用方与自检引用。
    /// 仍按“可选行各自加高”编写的旧自检需要随新契约更新。
    static let countdownRowHeight: CGFloat = 20
    static let pricingRowHeight: CGFloat = 20
    static let focusRowHeight: CGFloat = 20
    /// 专注、省钱灯、重置倒计时共用一条固定高度状态条。
    static let statusStripRowHeight: CGFloat = 20
    /// 状态条单项在完整形态下需要的宽度：图标 + 标签 + 数值 + 右侧胶囊。
    /// 低于这个宽度时完整文案必然溢出，于是按固定规则降级，不做运行时测量。
    static let statusItemMinimumLabelWidth: CGFloat = 200
    /// 两项并排时单项约 138 pt：只保留图标 + 短文案。
    static let statusItemMinimumCompactWidth: CGFloat = 120
    /// 建议 + 今日行、重置雷达行：单行信息，20 pt 已足够。
    static let adviceRowHeight: CGFloat = 20
    static let radarRowHeight: CGFloat = 20
    /// 32 pt 仍满足 macOS 指针热区，配合两次点击确认减少误触。
    static let nightWatchRowHeight: CGFloat = 32
    /// One account row: title + headline + quota-window line.
    static let compactAccountRowHeight: CGFloat = 50
    /// 统一内容边距：网格、每一行页脚、分隔线都对齐这一条竖线。
    /// 以前网格从 22 pt 起、建议行从 6 pt 起、雷达行从 8 pt 起，三套左边缘看着就是「没对齐」。
    static let contentInset: CGFloat = 10
    /// 顶部拖拽提示条（一根居中的短横线）占的高度，含上下留白。
    static let dragGrabberHeight: CGFloat = 9
    /// 建议行 (20) + 状态条 (20) + 雷达行 (20) + 待命行 (32)。
    /// 状态条高度固定：三个可选行只改变内容，不再各自增加 20pt。
    static let compactFooterHeight: CGFloat = adviceRowHeight + statusStripRowHeight + radarRowHeight + nightWatchRowHeight

    // MARK: 侧边条（rail）

    /// 竖条宽度固定：名称 + 数值在 148 pt 内容宽里排得下。
    static let railWidth: CGFloat = 168
    static let railRowHeight: CGFloat = 26
    static let railDragHeight: CGFloat = 9
    static let glanceWidth: CGFloat = 76
    static let glanceRowHeight: CGFloat = 31
    static let glanceBottomInset: CGFloat = 5
    static func glanceHeight(items: Int, statusRows: Int, alertRows: Int = 0) -> CGFloat {
        railDragHeight + CGFloat(items) * glanceRowHeight + glanceBottomInset
            + CGFloat(statusRows + alertRows) * railStatusHeight
    }
    static let railNightWatchHeight: CGFloat = 26
    static let railStatusHeight: CGFloat = 20
    /// 优惠单独一行，固定 20pt；未开启时留空，窗口高度不随开关变化。
    static let railPricingHeight: CGFloat = 20
    static let railContentInset: CGFloat = 10
    /// 数值列固定宽度：预算固定后名字宽度才稳定，不会"数值一长就把名字吃掉"。
    /// 72 pt 是账户行显示完整积分后的实测下限（`qa/rail-full-number-2026-11-16/logs/measured-widths-account-rows.txt`）：
    /// `Mini.value`（17 pt）下「1,729.7」66 pt、「96%」37 pt、「¥18.4」含前缀 48 pt，取 66 + 4 = 70 为下限；
    /// `Mini.caption`（9.5 pt）下最长的名字是「WorkBuddy AI」66 pt、「WorkBuddy」54 pt、「Qoder CN」46 pt、「百度搭子」38 pt，
    /// 名字预算 = 148 − 数值列 − 6，72 pt 时正好 70 pt = 66 + 4。再宽就吃掉名字余量，再窄装不下「1,729.7」。
    /// 万量级积分（实测「12,345.6」77 pt，已超 72 pt）由 `minimumScaleFactor(0.85)` 兜底，只缩字号、不截断数字。
    static let railValueWidth: CGFloat = 72
    /// 拖到距屏幕左右边缘 24 pt 内即吸附贴边。
    static let railSnapDistance: CGFloat = 24

    // MARK: 侧边条的视频算力区

    /// 「视频算力」标题行：只放图标 + 名称 + 右侧箭头，16 pt 足够，也不跟账户行抢字号。
    static let railVideoHeaderHeight: CGFloat = 16
    /// 平台行与账户行同高，整条竖条只有一种行高节奏。
    static let railVideoRowHeight: CGFloat = 26
    /// 视频行显示完整积分，数值列必须比账户行宽：账户行用 `railValueWidth` 72 pt
    /// （积分最多四位整数 + 1 位小数），视频行可能是七位数，所以单独给这一列，
    /// 账户行的名字与数值预算都不受影响。
    /// 92 pt 是按 `EnergyTypography.Mini.value`（17 pt rounded semibold + `monospacedDigit`）
    /// 用 `NSHostingView` 实测出来的（`qa/rail-full-number-2026-11-16/logs/measured-widths.txt`）：
    /// 「6,330」50 pt、「33,974」/「35,048」61 pt、「1,729.7」66 pt、「1,234,567」88 pt，
    /// 再留 4 pt 余量——88 pt 恰好等于七位带逗号的实测宽度，零余量会让任何一位多出来的数字直接触发缩小字号。
    /// 剩下的名字预算 148 − 92 − 6 = 50 pt，实测「小云雀」29 pt、「LibTV」26 pt 都装得下。
    static let railVideoValueWidth: CGFloat = 92

    /// 视频区高度：有平台行才有标题行，0 行就完全不占位（旧公式因此保持不变）。
    static let railDateHeight: CGFloat = 16

    static func railVideoHeight(_ videoRows: Int, dateRows: Int = 0) -> CGFloat {
        videoRows > 0 ? railVideoHeaderHeight + railVideoRowHeight * CGFloat(videoRows) + railDateHeight * CGFloat(dateRows) : 0
    }

    /// 9 (拖拽条) + 26 × 行数 + 视频区 (16 + 26 × 平台行) + 20 (优惠行) + 20 (状态行)。
    static func railHeight(rows: Int, videoRows: Int = 0) -> CGFloat {
        railDragHeight + railRowHeight * CGFloat(rows) + railVideoHeight(videoRows)
            + railPricingHeight + railStatusHeight
    }

    static func railSize(rows: Int, videoRows: Int = 0) -> CGSize {
        CGSize(width: railWidth, height: railHeight(rows: rows, videoRows: videoRows))
    }

    static let railResetCreditHeight: CGFloat = 20

    static let railAPIBenefitHeight: CGFloat = 32

    /// 侧栏 Codex 行下的两行预测（重置预测 / 福利预测）：与额度重置日期行同高，
    /// 维持「整条竖条只有 26 pt / 16 pt 两种节奏」的既有观感。
    static let railForecastHeight: CGFloat = railDateHeight
    static let railForecastMaxRows = 2

    struct RailContent {
        let readings: [BalanceReading]
        let codexResetRows: Int
        let resetCreditViewportRows: Int
        var showsResetCredit: Bool { resetCreditViewportRows > 0 }
        let showsAPIBenefit: Bool
        /// 账户行下方实际排下的额度重置日期行（目前只有 Antigravity：5 小时 + 每周）。
        let accountResetRows: [String: Int]
        /// Codex 日期行下实际排下的预测行：2 = 两行，1 = 合成一行双入口，0 = 没有空间。
        var radarForecastRows: Int = 0
        var showsNightWatch = false
        var size: CGSize
        var isGlance = false

        mutating func shorten(videoRows: Int, statusRows: Int, alertRows: Int = 0) {
            let count = readings.count + videoRows
            guard count > 0 else { return }
            let height = EnergyPanelLayout.glanceHeight(items: count, statusRows: statusRows, alertRows: alertRows)
            size = CGSize(width: EnergyPanelLayout.glanceWidth, height: min(height, size.height))
            isGlance = true
        }
    }

    /// `resetCreditCount` 为 0（没有可用卡或数量未知）时整段重置卡不占位；
    /// `apiBenefitRegistered` 为 false（未登记权益）时 API 行也不占位。
    /// `accountResetRowCounts` 是账户行下方要排的重置日期行数（按账户 id），
    /// 屏高不够时会截断，窗口高度只按实际排下的行数计算。
    static func railContent(readings: [BalanceReading], videoRows: Int, screenHeight: CGFloat,
                            resetCreditCount: Int = 1, apiBenefitRegistered: Bool = true,
                            codexDateCount: Int = 0, videoDateCount: Int = 0,
                            accountResetRowCounts: [String: Int] = [:],
                            forecastRowCount: Int = 0, includeNightWatch: Bool = false) -> RailContent {
        let ordered = railOrderedReadings(readings)
        let videoDatesHeight = CGFloat(videoDateCount) * railDateHeight
        let budget = screenHeight - videoDatesHeight - railHeight(rows: 0, videoRows: videoRows)
        var remaining = budget
        var visible: [BalanceReading] = []
        var codexDateRows = 0
        var showsReset = false
        var showsAPI = false
        var detailHeight: CGFloat = 0
        var accountResetRows: [String: Int] = [:]

        // 顺序模拟：每排下一个账户行后，再按剩余空间排它自己的日期行。
        // 这样 Codex 与 Antigravity 的日期行不会互相抢高度，账户数也按实际剩余空间截断。
        for reading in ordered {
            guard remaining >= railRowHeight else { break }
            remaining -= railRowHeight
            visible.append(reading)
            if reading.id == BalanceReading.codexID {
                // 短屏先为其余低余额账户保留行高，避免置顶后附加信息挤掉告警。
                let alerts = ordered.dropFirst().prefix {
                    $0.id != BalanceProvider.doubao.id && railEmphasizesLowBalance($0)
                }
                let availableBelowCodex = max(0, remaining - CGFloat(alerts.count) * railRowHeight)
                codexDateRows = min(codexDateCount,
                                    max(0, Int(floor((availableBelowCodex - railResetCreditHeight) / railDateHeight))))
                let afterDates = availableBelowCodex - CGFloat(codexDateRows) * railDateHeight
                showsReset = resetCreditCount > 0 && afterDates >= railResetCreditHeight
                showsAPI = apiBenefitRegistered
                    && afterDates >= (showsReset ? railResetCreditHeight : 0) + railAPIBenefitHeight
                let codexDetail = CGFloat(codexDateRows) * railDateHeight
                    + (showsReset ? railResetCreditHeight : 0) + (showsAPI ? railAPIBenefitHeight : 0)
                detailHeight += codexDetail
                remaining -= codexDetail
            } else if let desired = accountResetRowCounts[reading.id], desired > 0 {
                let rows = min(desired, max(0, Int(floor(remaining / railDateHeight))))
                accountResetRows[reading.id] = rows
                detailHeight += CGFloat(rows) * railDateHeight
                remaining -= CGFloat(rows) * railDateHeight
            }
        }

        var size = railSize(rows: visible.count, videoRows: videoRows)
        // 先保留原有账户、API 和视频区域，再用可用屏高展开更多卡。其余卡片在本区滚动。
        size.height += detailHeight + videoDatesHeight

        // 两行预测只吃「原有内容排完后的剩余高度」：这样既不会挤掉账户行，
        // 也不会遮住底栏。剩余不足一行时宁可不画，避免窗口高过屏幕。
        var radarForecastRows = 0
        if forecastRowCount > 0, visible.contains(where: { $0.id == BalanceReading.codexID }) {
            let desired = min(max(forecastRowCount, 0), railForecastMaxRows)
            let available = screenHeight - size.height
            if desired >= 2, available >= 2 * railForecastHeight {
                radarForecastRows = 2
            } else if available >= railForecastHeight {
                radarForecastRows = 1
            }
        }
        size.height += CGFloat(radarForecastRows) * railForecastHeight

        let extraCapacity = max(0, Int(floor((screenHeight - size.height) / railResetCreditHeight)))
        let extraRows = showsReset ? min(max(1, resetCreditCount) - 1, extraCapacity) : 0
        size.height += CGFloat(extraRows) * railResetCreditHeight
        // 先保留原有读数和预测。短屏仍可从「更多」设置待命。
        let showsNightWatch = includeNightWatch && size.height + railNightWatchHeight <= screenHeight
        if showsNightWatch { size.height += railNightWatchHeight }
        return RailContent(readings: visible, codexResetRows: codexDateRows,
                           resetCreditViewportRows: (showsReset ? 1 : 0) + extraRows,
                           showsAPIBenefit: showsAPI, accountResetRows: accountResetRows,
                           radarForecastRows: radarForecastRows, showsNightWatch: showsNightWatch, size: size)
    }

    /// 按可用屏高截断行数，至少保留一行，避免把 12 写死。
    /// 拖拽条、优惠行、状态行和视频区都恒定占位，必须先扣掉；
    /// 视频区优先保留，屏高不够时先砍账户行。
    static func railRowCapacity(screenHeight: CGFloat, videoRows: Int = 0) -> Int {
        let fixed = railDragHeight + railPricingHeight + railStatusHeight + railVideoHeight(videoRows)
        return max(1, Int(floor((screenHeight - fixed) / railRowHeight)))
    }

    /// 竖条实际渲染的账户行数：可见账户与屏高容量取小。
    static func railRows(visibleAccounts: Int, capacity: Int) -> Int {
        min(max(visibleAccounts, 0), max(capacity, 1))
    }

    static func railRows(visibleAccounts: Int, screenHeight: CGFloat) -> Int {
        railRows(visibleAccounts: visibleAccounts, capacity: railRowCapacity(screenHeight: screenHeight))
    }

    static let railLowPercentThreshold = CreditAlert.percentLimit

    static func railEmphasizesLowBalance(_ reading: BalanceReading) -> Bool {
        reading.hasLowBalance
    }

    /// 读不到数的账户（失败 / 未配置）。这不是告警，是「需要用户处理」的状态，
    /// 竖条上只用次要色，不标红。
    static func railShowsProblemState(_ reading: BalanceReading) -> Bool {
        switch reading.state {
        case .failed, .unconfigured: return true
        case .ok, .stale, .loading: return false
        }
    }

    /// Codex 固定在首位，其余按百分比告警、金额告警、问题状态、普通账户排序。
    static func railOrderedReadings(_ readings: [BalanceReading]) -> [BalanceReading] {
        func order(_ reading: BalanceReading, index: Int) -> (Int, Double, Int) {
            if reading.id == BalanceReading.codexID { return (-1, 0, index) }
            if reading.id == BalanceProvider.doubao.id { return (4, 0, index) }
            if railEmphasizesLowBalance(reading) {
                if reading.isCreditBalance || reading.id == "deepseek" {
                    let yuan = reading.balanceAlert?.estimate(reading.numericValue) ?? reading.numericValue ?? 0
                    return (1, yuan, index)
                }
                if let percent = reading.percent { return (0, Double(percent), index) }
            }
            return (railShowsProblemState(reading) ? 2 : 3, 0, index)
        }
        return readings.enumerated()
            .map { (key: order($0.element, index: $0.offset), reading: $0.element) }
            .sorted { $0.key < $1.key }
            .map(\.reading)
    }

    /// The account grid wraps its rows in 2pt vertical padding top and bottom;
    /// the window must reserve those 4pt or the footer overflows the frame.
    static let compactGridVerticalPadding: CGFloat = 4

    /// 网格中实际展示的账户数：按 readings 原序最多取 12 个。
    static func visibleAccountCount(for accounts: Int) -> Int {
        min(max(accounts, 0), compactVisibleAccountLimit)
    }

    /// 超出网格、只在总览里出现的账户数。
    static func hiddenAccountCount(for accounts: Int) -> Int {
        max(accounts - visibleAccountCount(for: accounts), 0)
    }

    /// 网格实际渲染的账户，顺序与传入 readings 一致。
    static func visibleAccounts<Element>(_ readings: [Element]) -> [Element] {
        Array(readings.prefix(compactVisibleAccountLimit))
    }

    /// 0 个账户保留一行空状态；1–3 一行；4–6 两行；7–9 三行；10–12 四行。
    static func accountRows(for accounts: Int) -> Int {
        let visible = visibleAccountCount(for: accounts)
        return max(1, (visible + compactAccountColumns - 1) / compactAccountColumns)
    }

    static func compactBaseSize(accounts: Int = 6, showsCountdown: Bool, showsPricing: Bool = false,
                                showsFocus: Bool = false) -> CGSize {
        let accountHeight = compactAccountRowHeight * CGFloat(accountRows(for: accounts))
        return CGSize(
            width: compactWidth,
            height: accountHeight + compactGridVerticalPadding + compactFooterHeight + dragGrabberHeight
        )
    }

    static func size(
        for mode: EnergyPanelMode,
        accounts: Int = 6,
        compactSize: CompactPanelSize = .load(),
        showsCountdown: Bool = false,
        showsPricing: Bool = false,
        showsFocus: Bool = false
    ) -> CGSize {
        let scale = compactSize.scale
        guard mode == .compact else {
            return CGSize(width: expandedSize.width * scale, height: expandedSize.height * scale)
        }
        let base = compactBaseSize(accounts: accounts, showsCountdown: showsCountdown, showsPricing: showsPricing,
                                   showsFocus: showsFocus)
        return CGSize(
            width: base.width * scale,
            height: base.height * scale
        )
    }

    /// 状态条单项形态。Mini 宽度固定，项数决定每项可用宽度，因此按项数确定性降级。
    enum StatusStripItemStyle: Equatable {
        /// 完整文案：1 项时保留。
        case full
        /// 图标 + 短文案：2 项时使用。
        case compact
        /// 仅 SF Symbol 图标：3 项时使用。
        case icon
    }

    /// 当前实际显示项数对应的形态：
    /// 1 项（约 276 pt）→ full；2 项（约 138 pt）→ compact；3 项（约 92 pt）→ icon。
    /// 侧边条传入自己的可用宽度，仍复用同一条降级规则，不另写一套。
    static func statusStripPresentation(for itemCount: Int,
                                        availableWidth: CGFloat = compactWidth) -> StatusStripItemStyle {
        guard itemCount > 0 else { return .full }
        let itemWidth = (availableWidth - 2 * contentInset) / CGFloat(itemCount)
        if itemWidth >= statusItemMinimumLabelWidth { return .full }
        if itemWidth >= statusItemMinimumCompactWidth { return .compact }
        return .icon
    }

    /// 竖条状态行专用阈值：整条只有 168pt，两项各约 74pt，套用横条的 120 阈值会直接掉到
    /// 纯图标形态——只剩一个计时图标和一个绿点，用户看不出是什么。竖条里"图标 + 两三个字"
    /// 在 60pt 以上就够读，所以单独给一套更低的阈值。
    static let railStatusItemMinimumLabelWidth: CGFloat = 140
    static let railStatusItemMinimumCompactWidth: CGFloat = 44

    static func railStatusStripPresentation(for itemCount: Int) -> StatusStripItemStyle {
        guard itemCount > 0 else { return .full }
        let itemWidth = (railWidth - 2 * railContentInset) / CGFloat(itemCount)
        if itemWidth >= railStatusItemMinimumLabelWidth { return .full }
        if itemWidth >= railStatusItemMinimumCompactWidth { return .compact }
        return .icon
    }
}
