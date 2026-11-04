import CoreGraphics

enum EnergyPanelLayout {
    /// Expanded dashboard. Every tab scrolls as a whole page, so this is the
    /// visible viewport rather than a content height: 540 pt keeps the account
    /// summary plus two or three project rows above the fold on the usage tab.
    static let expandedSize = CGSize(width: 420, height: 540)
    /// Account cells sit in a three-column grid so the six visible accounts
    /// (two rows) never squeeze their titles. 296 pt gives each column ~98 pt,
    /// which still holds "1989.6" at the 17 pt headline without shrinking.
    static let compactWidth: CGFloat = 296
    /// Mini 条最多展示 2 行 × 3 列；第 7 个账户起退出网格，只在总览里出现。
    static let compactAccountColumns = 3
    static let compactMaxAccountRows = 2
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
    /// The account grid wraps its rows in 2pt vertical padding top and bottom;
    /// the window must reserve those 4pt or the footer overflows the frame.
    static let compactGridVerticalPadding: CGFloat = 4

    /// 网格中实际展示的账户数：按 readings 原序最多取 6 个。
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

    /// 0 个账户保留一行空状态；1–3 一行；4–6 两行；7 个以上仍两行。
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
    enum StatusStripItemStyle {
        /// 完整文案：1 项时保留。
        case full
        /// 图标 + 短文案：2 项时使用。
        case compact
        /// 仅 SF Symbol 图标：3 项时使用。
        case icon
    }

    /// 当前实际显示项数对应的形态：
    /// 1 项（约 276 pt）→ full；2 项（约 138 pt）→ compact；3 项（约 92 pt）→ icon。
    static func statusStripPresentation(for itemCount: Int) -> StatusStripItemStyle {
        guard itemCount > 0 else { return .full }
        let itemWidth = (compactWidth - 2 * contentInset) / CGFloat(itemCount)
        if itemWidth >= statusItemMinimumLabelWidth { return .full }
        if itemWidth >= statusItemMinimumCompactWidth { return .compact }
        return .icon
    }
}
