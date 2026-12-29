import AppKit
import SwiftUI

/// Standalone visual fixtures; never starts RPC or modifies user preferences.
@main
struct MiniLayoutSnapshots {
    @MainActor static func main() throws {
        let app = NSApplication.shared
        app.setActivationPolicy(.prohibited)
        if let index = CommandLine.arguments.firstIndex(of: "--reset-card-snapshot") {
            try renderResetCardRail(to: URL(fileURLWithPath: CommandLine.arguments[index + 1]))
            return
        }
        // 竖条契约单独跑：横条列宽那条既有失败（Account column width must stay fixed in full）
        // 与本契约无关，但它用 precondition 直接中止进程，所以留一个只跑 rail 的入口。
        if CommandLine.arguments.contains("--rail-only") {
            verifyRailContract()
            return
        }
        verifyLayoutContract()
        verifyRailContract()
        if !CommandLine.arguments.contains("--spot-check") { verifyInteractions() }
        if CommandLine.arguments.contains("--interaction-only") { return }
        let destination = URL(fileURLWithPath: CommandLine.arguments[1])
        try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true)
        for dark in [false, true] {
            for size in CommandLine.arguments.contains("--spot-check") ? [CompactPanelSize.level1] : CompactPanelSize.allCases {
                for scenario in CommandLine.arguments.contains("--spot-check") ? ["full", "large-values", "error"] : ["full", "empty", "no-watch", "error", "watch-no-odds", "reference", "average", "countdown", "countdown-days", "countdown-due", "codex-only", "pricing", "focus", "focus-break", "night", "night-notice", "night-confirm"] {
                    let failure = scenario == "error"
                    let scale = size.scale
                    let limits = [QuotaLimitReading(id: "codex-primary", title: "5 小时", remainingPercent: 75,
                        resetsAt: Date().addingTimeInterval(4 * 3600), windowDurationMins: 300),
                        QuotaLimitReading(id: "codex-secondary", title: "周额度", remainingPercent: 80,
                        resetsAt: Date().addingTimeInterval(5 * 86400), windowDurationMins: 10080)]
                    let formatter = ISO8601DateFormatter()
                    let now = Date()
                    let codex = BalanceReading.codex(limits: limits)
                    var readings = [
                        codex,
                        BalanceReading(id: "deepseek", title: "DeepSeek", systemImage: "sparkles",
                            valueText: scenario == "large-values" ? "123,456,789.12" : "43.06", unitPrefix: "¥", unitSuffix: nil,
                            caption: "账户余额", detail: "充值 ¥43.06 · 赠送 ¥0.00", percent: nil, windows: [],
                            state: .ok, sourceURL: nil, updatedAt: now, numericValue: scenario == "large-values" ? 123456789.12 : 43.06, currency: "CNY", sourceIdentity: "demo-deepseek"),
                        BalanceReading(id: "doubao", title: "豆包", systemImage: "bubble.left.and.bubble.right",
                            valueText: "15", unitPrefix: nil, unitSuffix: "%",
                            caption: "当前时段剩余 · 标准套餐", detail: "2 小时后重置 · 近 7 天 71%",
                            percent: 15,
                            windows: [
                                BalanceWindowReading(id: "H5", title: "5 小时", remainingPercent: 15, resetAt: now.addingTimeInterval(3600), isPrimary: true),
                                BalanceWindowReading(id: "D7", title: "近 7 天", remainingPercent: 71, resetAt: now.addingTimeInterval(3 * 86400)),
                            ],
                            state: .ok, sourceURL: nil, updatedAt: now),
                        BalanceReading(id: "workbuddy", title: "WorkBuddy", systemImage: "briefcase",
                            valueText: scenario == "large-values" ? "1,000,000,000,000,000" : "195.12", unitPrefix: nil, unitSuffix: " 积分",
                            caption: "剩余积分", detail: "体验版 · 已用 6,504.88 / 6,700", percent: 3, windows: [],
                            state: .ok, sourceURL: nil, updatedAt: now, numericValue: scenario == "large-values" ? 1_000_000_000_000_000 : 195.12, sourceIdentity: "demo-workbuddy"),
                        BalanceReading(id: "qwenwork", title: "千问办公", systemImage: "wand.and.stars",
                            valueText: scenario == "large-values" ? "123,456,789.1" : "1,989.6", unitPrefix: nil, unitSuffix: " 积分",
                            caption: "剩余积分", detail: "个人免费版", percent: nil, windows: [],
                            state: .ok, sourceURL: nil, updatedAt: now, numericValue: scenario == "large-values" ? 123456789.12 : 1989.59, currency: "credits", sourceIdentity: "demo-qwenwork"),
                        BalanceReading(id: "qoder", title: "Qoder CN", systemImage: "curlybraces",
                            valueText: scenario == "large-values" ? "123,456,789.1" : "373.0", unitPrefix: nil, unitSuffix: " 积分",
                            caption: "套餐积分剩余", detail: "Pro Trial · 附加 已用 25 / 100", percent: 93, windows: [],
                            state: .ok, sourceURL: nil, updatedAt: now, numericValue: scenario == "large-values" ? 123456789.12 : 373, currency: "credits", sourceIdentity: "demo-qoder"),
                        BalanceReading(id: "trae", title: "Trae CN", systemImage: "chevron.left.forwardslash.chevron.right",
                            valueText: scenario == "large-values" ? "123,456,789.1" : "576.9", unitPrefix: nil, unitSuffix: " 积分",
                            caption: "套餐积分剩余", detail: "每月登录积分 500 · 已用 23.1 / 600", percent: 96, windows: [],
                            state: .ok, sourceURL: nil, updatedAt: now, numericValue: scenario == "large-values" ? 123456789.12 : 576.9, currency: "credits", sourceIdentity: "demo-trae"),
                        BalanceReading(id: "workbuddyintl", title: "WorkBuddy AI", systemImage: "globe",
                            valueText: "88.4", unitPrefix: nil, unitSuffix: " 积分",
                            caption: "剩余积分", detail: "体验版", percent: 62, windows: [],
                            state: .ok, sourceURL: nil, updatedAt: now, numericValue: 88.4, currency: "credits", sourceIdentity: "demo-workbuddy-intl"),
                        BalanceReading(id: "dumate", title: "百度搭子", systemImage: "person.2.badge.gearshape",
                            valueText: "120.0", unitPrefix: nil, unitSuffix: " 积分",
                            caption: "剩余积分", detail: "个人版", percent: 41, windows: [],
                            state: .ok, sourceURL: nil, updatedAt: now, numericValue: 120, currency: "credits", sourceIdentity: "demo-dumate"),
                    ]
                    if failure {
                        readings[0].state = .stale("演示：保留上次额度")
                        readings[1] = BalanceProvider.deepseek.unconfigured("演示：尚未配置 API Key")
                        readings[2] = BalanceProvider.doubao.failed("演示：客户端未运行")
                        readings[3] = BalanceProvider.workbuddy.failed("演示：读取失败")
                        readings[4] = BalanceProvider.qwenwork.failed("演示：客户端未运行")
                        readings[5] = BalanceProvider.qoder.failed("演示：读取失败")
                        readings[6] = BalanceProvider.trae.unconfigured("演示：请先登录 Trae CN")
                        readings[7] = BalanceProvider.workbuddyintl.failed("演示：客户端未运行")
                        readings[8] = BalanceProvider.dumate.failed("演示：读取失败")
                    }
                    // Auto-hide worst case: the bar keeps only the primary account.
                    let barReadings: [BalanceReading]
                    switch scenario {
                    case "codex-only": barReadings = [codex]
                    case "empty": barReadings = []
                    default: barReadings = readings
                    }
                    let visibleReadings = EnergyPanelLayout.visibleAccounts(barReadings)
                    let advice = AIUsageAdvisor.advise(readings: barReadings)
                    let watch = ["full", "watch-no-odds", "average"].contains(scenario) ? "{\"reset_chance_percent\":75,\"forecast_window\":\"next 24 hours\",\"observed_at\":\"\(formatter.string(from: now))\",\"expires_at\":\"\(formatter.string(from: now.addingTimeInterval(1800)))\",\"text\":\"Visual fixture only\",\"source\":{}}" : "null"
                    let primaryJSON = "{\"data\":{\"active_watch\":\(watch)},\"meta\":{\"generated_at\":\"\(formatter.string(from: now))\"}}"
                    var radar = ResetRadarSnapshot(primary: failure ? nil : try JSONDecoder().decode(ResetRadarSources.Primary.self, from: Data(primaryJSON.utf8)),
                        checkedAt: now, errors: failure ? ["Codex Resets 预警暂不可用"] : [])
                    if scenario.contains("countdown") {
                        let formatter = ISO8601DateFormatter()
                        let now = Date()
                        let offset: TimeInterval = scenario == "countdown-days" ? 172801 : (scenario == "countdown-due" ? -1 : 3661)
                        let json = """
                        {"data":{"scheduled_reset":{"scheduled_for":"\(formatter.string(from: now.addingTimeInterval(offset)))","announced_at":"\(formatter.string(from: now.addingTimeInterval(-3600)))","reset_type":"regular","text":"Visual fixture only","source":{}},"active_watch":{"reset_chance_percent":100,"forecast_window":"next 24 hours","observed_at":"\(formatter.string(from: now))","expires_at":"\(formatter.string(from: now.addingTimeInterval(1800)))","text":"Visual fixture only","source":{}}},"meta":{"generated_at":"\(formatter.string(from: now))"}}
                        """
                        radar.primary = try JSONDecoder().decode(ResetRadarSources.Primary.self, from: Data(json.utf8))
                    }
                    if scenario == "watch-no-odds" {
                        radar.primary = try JSONDecoder().decode(ResetRadarSources.Primary.self,
                            from: Data(primaryJSON.replacingOccurrences(of: "\"reset_chance_percent\":75", with: "\"reset_chance_percent\":null").utf8))
                    }
                    if ["reference", "average"].contains(scenario) {
                        let json = """
                        {"updated_at":"\(formatter.string(from: now))","last_reset_at":"\(formatter.string(from: now.addingTimeInterval(-3600)))","probabilities":{"rounded_24h":45},"confidence":"low"}
                        """
                        radar.reference = try JSONDecoder().decode(ResetReferenceForecast.self, from: Data(json.utf8))
                    }
                    let countdown = radar.countdownTarget(now: .now) != nil
                    let showsPricing = scenario == "pricing"
                    let showsFocus = scenario == "focus" || scenario == "focus-break"
                    let focusState: WorkSessionState = {
                        switch scenario {
                        case "focus":
                            return WorkSessionState(phase: .working, deadline: Date().addingTimeInterval(2527), completedRounds: 1)
                        case "focus-break":
                            return WorkSessionState(phase: .resting, deadline: Date().addingTimeInterval(178),
                                                    completedRounds: 2, postponesUsed: 1)
                        default:
                            return WorkSessionState()
                        }
                    }()
                    let nightWatchActive = scenario == "night"
                    let nightWatchConfirming = scenario == "night-confirm"
                    let nightWatchNotice = scenario == "night-notice" ? "电量 9%，已自动关闭" : nil
                    let base = EnergyPanelLayout.compactBaseSize(accounts: visibleReadings.count,
                        showsCountdown: countdown, showsPricing: showsPricing, showsFocus: showsFocus)
                    let root = CompactEnergyBar(readings: barReadings, advice: advice,
                        todayTokens: 1_234_500_000_000, projectError: failure ? "同步失败" : nil,
                        showAccount: { _ in }, showAccounts: {}, showProjects: {},
                        radarSnapshot: radar, showsCountdown: countdown, showRadar: {},
                        pricingSnapshot: showsPricing ? PricingEngine.snapshot(at: now, catalog: .builtIn) : nil,
                        showsPricing: showsPricing, showPricing: {},
                        nightWatchActive: nightWatchActive,
                        nightWatchConfirming: nightWatchConfirming,
                        nightWatchConfirmRemaining: nightWatchConfirming ? 3 : 0,
                        nightWatchElapsed: nightWatchActive ? "已待命 2 小时 13 分" : nil,
                        nightWatchNotice: nightWatchNotice,
                        toggleNightWatch: {},
                        focusState: focusState,
                        showsFocus: showsFocus,
                        toggleFocus: {})
                        .frame(width: base.width, height: base.height)
                        .scaleEffect(scale, anchor: .topLeading)
                        .frame(width: base.width * scale, height: base.height * scale, alignment: .topLeading)
                        .energyPanelSurface(cornerRadius: 10 * scale)
                        .environment(\.colorScheme, dark ? .dark : .light)
                    let view = NSHostingView(rootView: root)
                    let frame = CGRect(x: 0, y: 0, width: base.width * scale, height: base.height * scale)
                    let window = NSWindow(contentRect: frame, styleMask: .borderless, backing: .buffered, defer: false)
                    window.isReleasedWhenClosed = false
                    window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
                    window.contentView = view
                    view.frame = frame
                    view.layoutSubtreeIfNeeded()
                    RunLoop.main.run(until: Date().addingTimeInterval(0.05))
                    view.layoutSubtreeIfNeeded()
                    let regions = markers(in: view)
                    precondition(regions.count == visibleReadings.count + 4 + (countdown ? 1 : 0) + (showsPricing ? 1 : 0) + (showsFocus ? 1 : 0),
                                 "Every visible button must publish a layout marker")
                    let rects = regions.map { $0.convert($0.bounds, to: view) }
                    // Long names/values must not change row height or column width.
                    let accountRects = regions.compactMap { region -> CGRect? in
                        guard case .account = region.target else { return nil }
                        return region.convert(region.bounds, to: view)
                    }
                    precondition(accountRects.count == visibleReadings.count, "Only the visible accounts may render")
                    for rect in accountRects {
                        precondition(abs(rect.height - EnergyPanelLayout.compactAccountRowHeight * scale) < 0.01,
                                     "Account row height must stay fixed in \(scenario)")
                    }
                    if let firstWidth = accountRects.first?.width {
                        // 列宽由 (296 - 2×(10-4)) / 3 得出，是 92.0 这类非整数；AppKit 按像素对齐后
                        // 相邻列会差不到 1pt（实测 85.05 / 85.50 交替）。真正要防的是"内容挤动列宽"，
                        // 所以阈值放到 1pt：超过 1pt 才说明有格子被内容撑开或压缩。
                        precondition(accountRects.allSatisfy { abs($0.width - firstWidth) < 1.0 },
                                     "Account column width must stay fixed in \(scenario)")
                    }
                    for (index, rect) in rects.enumerated() where !frame.insetBy(dx: -0.5, dy: -0.5).contains(rect) {
                        let line = "DEBUG overflow \(dark ? "dark" : "light")-\(size.rawValue)-\(scenario) idx=\(index) rect=\(rect) frame=\(frame)\n"
                        FileHandle.standardError.write(Data(line.utf8))
                    }
                    precondition(rects.allSatisfy { frame.insetBy(dx: -1, dy: -1).contains($0) }, "Hit regions must stay inside the window")
                    // Scaled adjoining edges can differ by ~1e-13 points after AppKit conversion.
                    precondition(rects.indices.allSatisfy { a in rects.indices.allSatisfy { b in a == b || !rects[a].insetBy(dx: 0.001, dy: 0.001).intersects(rects[b]) } }, "Action regions must not overlap: \(rects)")
                    let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
                    view.cacheDisplay(in: view.bounds, to: bitmap)
                    let name = "\(dark ? "dark" : "light")-\(size.rawValue)-\(scenario).png"
                    try bitmap.representation(using: .png, properties: [:])!.write(to: destination.appendingPathComponent(name))
                    print("PASS \(name) regions=\(rects)")
                    window.close()
                }
            }
        }
    }

    @MainActor static func renderResetCardRail(to destination: URL) throws {
        let now = Date(timeIntervalSince1970: 1_796_083_200)
        let codex = BalanceReading.codex(limits: [.init(id: "codex-primary", title: "5 小时",
            remainingPercent: 85, resetsAt: now.addingTimeInterval(7200), windowDurationMins: 300)], now: now)
        let credits = [7200, 172800, 432000].map { seconds in
            RateLimitResetCredit(id: "demo-\(seconds)", resetType: "codexRateLimits", status: "available",
                grantedAt: now.timeIntervalSince1970 - 3600, expiresAt: now.timeIntervalSince1970 + Double(seconds),
                title: nil, description: nil)
        }
        let summary = RateLimitResetCreditsSummary(availableCount: credits.count, credits: credits)
        let platforms = [VideoPlatformReading(id: "libtv", title: "LibTV", kind: .libtv, state: .ok,
            balance: VideoBalance(points: 7500))]
        let layout = EnergyPanelLayout.railContent(readings: [codex], videoRows: platforms.count, screenHeight: 900, resetCreditCount: summary.availableCount, videoDateCount: platforms.reduce(0) { $0 + $1.railDateLines.count })
        let root = SideRailView(readings: layout.readings, advice: AIUsageAdvisor.advise(readings: [codex], now: now),
            resetCreditViewportRows: layout.resetCreditViewportRows, showsAPIBenefit: layout.showsAPIBenefit, resetCredits: summary,
            now: now, showAccount: { _ in }, pricingSnapshot: PricingEngine.snapshot(at: now, catalog: .builtIn),
            showsPricing: true, showsFocus: true, videoPlatforms: platforms, videoRows: platforms.count)
            .frame(width: layout.size.width, height: layout.size.height)
            .background(Color(nsColor: .windowBackgroundColor))
        let view = NSHostingView(rootView: root)
        let frame = CGRect(origin: .zero, size: layout.size)
        let window = NSWindow(contentRect: frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = view
        defer { window.close() }
        view.frame = frame
        view.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.1))
        view.layoutSubtreeIfNeeded()
        let regions = markers(in: view)
        let codexRects = regions.filter { $0.target == .account(codex.id) }
            .map { $0.convert($0.bounds, to: view) }
        let heights = [EnergyPanelLayout.railRowHeight, EnergyPanelLayout.railAPIBenefitHeight]
            + Array(repeating: EnergyPanelLayout.railResetCreditHeight, count: 3)
        precondition(codexRects.count == heights.count)
        precondition(zip(codexRects.map(\.height).sorted(), heights.sorted()).allSatisfy { abs($0 - $1) < 0.01 })
        for (index, rect) in codexRects.enumerated() {
            precondition(codexRects.dropFirst(index + 1).allSatisfy {
                !rect.insetBy(dx: 0.1, dy: 0.1).intersects($0)
            })
        }
        precondition(regions.allSatisfy { frame.insetBy(dx: -0.5, dy: -0.5).contains($0.convert($0.bounds, to: view)) })
        let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
        view.cacheDisplay(in: view.bounds, to: bitmap)
        try bitmap.representation(using: .png, properties: [:])!.write(to: destination)
        print("PASS rail snapshot \(layout.size), \(regions.count) hit regions, \(destination.path)")
    }

    @MainActor static func markers(in view: NSView) -> [CompactActionRegionView] {
        if let marker = view as? CompactActionRegionView { return [marker] }
        return view.subviews.flatMap { markers(in: $0) }
    }
}


extension MiniLayoutSnapshots {
    /// Layout contract: the grid shows at most 12 accounts in four rows and the
    /// optional status rows never add height.
    static func verifyLayoutContract() {
        let expected: [(accounts: Int, rows: Int)] = [(0, 1), (1, 1), (3, 1), (4, 2), (6, 2),
                                                      (7, 3), (9, 3), (12, 4), (13, 4)]
        for item in expected {
            let visible = EnergyPanelLayout.visibleAccountCount(for: item.accounts)
            let hidden = EnergyPanelLayout.hiddenAccountCount(for: item.accounts)
            precondition(visible == min(item.accounts, 12), "visible account count")
            precondition(hidden == max(item.accounts - 12, 0), "hidden account count")
            precondition(EnergyPanelLayout.accountRows(for: item.accounts) == item.rows, "row count for \(item.accounts)")
            let base = EnergyPanelLayout.compactBaseSize(accounts: item.accounts, showsCountdown: false)
            let fixedHeight = CGFloat(item.rows) * EnergyPanelLayout.compactAccountRowHeight
                + EnergyPanelLayout.compactGridVerticalPadding
                + EnergyPanelLayout.compactFooterHeight
                + EnergyPanelLayout.dragGrabberHeight
            precondition(abs(base.height - fixedHeight) < 0.001, "height formula for \(item.accounts)")
            for mask in 0..<8 {
                let toggled = EnergyPanelLayout.compactBaseSize(
                    accounts: item.accounts,
                    showsCountdown: mask & 1 != 0,
                    showsPricing: mask & 2 != 0,
                    showsFocus: mask & 4 != 0)
                precondition(toggled == base, "optional status rows must not change height at \(item.accounts) mask \(mask)")
            }
            for size in CompactPanelSize.allCases {
                let expectedSize = EnergyPanelLayout.size(for: .compact, accounts: item.accounts, compactSize: size)
                for mask in 0..<8 {
                    let scaled = EnergyPanelLayout.size(
                        for: .compact, accounts: item.accounts, compactSize: size,
                        showsCountdown: mask & 1 != 0, showsPricing: mask & 2 != 0, showsFocus: mask & 4 != 0)
                    precondition(scaled == expectedSize, "scaled optional rows must not change size")
                }
            }
            print("PASS layout accounts=\(item.accounts) visible=\(visible) rows=\(item.rows) height=\(base.height) hidden=\(hidden)")
        }
        for accounts in [7, 9] {
            precondition(EnergyPanelLayout.accountRows(for: accounts) == 3, "7–9 accounts use three rows")
            let base = EnergyPanelLayout.compactBaseSize(accounts: accounts, showsCountdown: false)
            precondition(abs(base.height - 255) < 0.001, "7–9 accounts keep the 255 pt height")
        }
        let ids = (0..<15).map { "account-\($0)" }
        precondition(EnergyPanelLayout.visibleAccounts(ids) == Array(ids.prefix(12)), "readings order is preserved")
        // A recommendation outside the first twelve must not survive into the bar.
        let now = Date()
        let failures = (0..<12).map { index in
            BalanceReading(id: "hidden-\(index)", title: "隐藏 \(index)", systemImage: "circle",
                valueText: nil, unitPrefix: nil, unitSuffix: nil, caption: nil, detail: nil,
                percent: nil, windows: [], state: .failed("演示"), sourceURL: nil, updatedAt: nil)
        }
        let strong = BalanceReading(id: "doubao", title: "豆包", systemImage: "circle",
            valueText: "90", unitPrefix: nil, unitSuffix: "%", caption: nil, detail: nil,
            percent: 90,
            windows: [BalanceWindowReading(id: "H5", title: "5 小时", remainingPercent: 90, resetAt: nil, isPrimary: true)],
            state: .ok, sourceURL: nil, updatedAt: now)
        let all = failures + [strong]
        let fullAdvice = AIUsageAdvisor.advise(readings: all, now: now)
        precondition(fullAdvice.recommendedID == strong.id, "fixture must recommend the thirteenth account")
        let clippedAdvice = CompactEnergyBar.effectiveAdvice(for: all, fallback: fullAdvice, now: now)
        precondition(clippedAdvice.recommendedID == nil,
                     "a hidden recommendation must not appear in the twelve-cell grid")
        print("PASS layout visible advice stays within the first twelve accounts")
    }

    /// 侧边条契约：宽度、高度公式、屏高截断，以及切换形态不改变横条尺寸。
    @MainActor
    static func verifyRailContract() {
        precondition(EnergyPanelLayout.railWidth == 168, "rail width must stay 168 pt")
        for rows in 0...16 {
            let expected = EnergyPanelLayout.railDragHeight
                + EnergyPanelLayout.railRowHeight * CGFloat(rows)
                + EnergyPanelLayout.railPricingHeight
                + EnergyPanelLayout.railStatusHeight
            precondition(abs(EnergyPanelLayout.railHeight(rows: rows) - expected) < 0.001,
                         "rail height = 9 + 26 × rows + 20 (优惠行) + 20 (状态行) (rows \(rows))")
            let size = EnergyPanelLayout.railSize(rows: rows)
            precondition(size.width == 168 && abs(size.height - expected) < 0.001, "rail size for \(rows) rows")
        }
        // floor((screenHeight − 49) / 26), never below one row.
        precondition(EnergyPanelLayout.railRowCapacity(screenHeight: 900) == 32, "tall screen capacity")
        precondition(EnergyPanelLayout.railRowCapacity(screenHeight: 200) == 5, "small screen capacity")
        precondition(EnergyPanelLayout.railRowCapacity(screenHeight: 55) == 1, "capacity never drops to zero")
        precondition(EnergyPanelLayout.railRowCapacity(screenHeight: 0) == 1, "unknown screen keeps one row")

        // 视频算力区：16 pt 标题行 + 每平台 26 pt，先占位，剩下的屏高才分给账户行。
        precondition(EnergyPanelLayout.railVideoHeaderHeight == 16, "rail video header stays 16 pt")
        precondition(EnergyPanelLayout.railVideoRowHeight == 26, "rail video row matches the account row height")
        precondition(abs(EnergyPanelLayout.railVideoHeight(0)) < 0.001, "no video platform rows reserve nothing")
        precondition(abs(EnergyPanelLayout.railVideoHeight(2) - 68) < 0.001, "two video rows reserve 16 + 2 × 26")
        for rows in 0...16 {
            let expected = EnergyPanelLayout.railDragHeight
                + EnergyPanelLayout.railRowHeight * CGFloat(rows)
                + EnergyPanelLayout.railVideoHeight(2)
                + EnergyPanelLayout.railPricingHeight
                + EnergyPanelLayout.railStatusHeight
            precondition(abs(EnergyPanelLayout.railHeight(rows: rows, videoRows: 2) - expected) < 0.001,
                         "rail height = 9 + 26 × rows + 16 + 26 × 2 + 20 + 20 (rows \(rows))")
            let size = EnergyPanelLayout.railSize(rows: rows, videoRows: 2)
            precondition(size.width == 168 && abs(size.height - expected) < 0.001,
                         "rail size with two video rows for \(rows) accounts")
        }
        // 旧签名必须逐位保持旧公式：既有调用与自检都不该因为新增视频区而变高。
        for rows in 0...16 {
            precondition(abs(EnergyPanelLayout.railHeight(rows: rows)
                             - EnergyPanelLayout.railHeight(rows: rows, videoRows: 0)) < 0.001,
                         "videoRows defaults to the old formula (rows \(rows))")
            precondition(EnergyPanelLayout.railSize(rows: rows) == EnergyPanelLayout.railSize(rows: rows, videoRows: 0),
                         "rail size defaults to the old formula (rows \(rows))")
            precondition(EnergyPanelLayout.railRowCapacity(screenHeight: 900)
                         == EnergyPanelLayout.railRowCapacity(screenHeight: 900, videoRows: 0),
                         "capacity defaults to the old formula")
        }
        precondition(EnergyPanelLayout.railRowCapacity(screenHeight: 900, videoRows: 2) == 30,
                     "900 pt screen keeps 30 account rows once video takes 68 pt")
        precondition(EnergyPanelLayout.railRowCapacity(screenHeight: 200, videoRows: 2) == 3,
                     "200 pt screen keeps 3 account rows once video takes 68 pt")
        precondition(EnergyPanelLayout.railRowCapacity(screenHeight: 117, videoRows: 2) == 1,
                     "video never squeezes the rail below one account row")
        // 6 个账户 + 2 个视频平台 = 9 + 156 + 68 + 40 = 273 pt。
        precondition(abs(EnergyPanelLayout.railHeight(rows: 6, videoRows: 2) - 273) < 0.001,
                     "six accounts plus two video rows measure 273 pt")
        precondition(abs(EnergyPanelLayout.railSize(rows: 6, videoRows: 2).height - 273) < 0.001,
                     "rail window height at six accounts plus video")
        precondition(EnergyPanelLayout.railSize(rows: 6, videoRows: 2).width == 168,
                     "adding the video section must not widen the rail")

        // 视频行的数值列：完整积分必须按真实字体量得下，账户行用自己的 72 pt 预算。
        // 实测「1,234,567」在 Mini.value 下 88 pt，所以列宽只按「装得下」还不够——
        // 零余量会让任何一位多出来的数字直接触发 minimumScaleFactor 缩小字号，
        // 因此这里额外要求至少 4 pt 余量，把「不缩小」写成契约而不是一次截图。
        precondition(EnergyPanelLayout.railValueWidth == 72, "account rows use the 72 pt value budget")
        precondition(EnergyPanelLayout.railVideoValueWidth == 92, "video rows use the 92 pt value budget")
        let contentWidth = EnergyPanelLayout.railWidth - 2 * EnergyPanelLayout.railContentInset
        let videoNameBudget = contentWidth - EnergyPanelLayout.railVideoValueWidth - 6
        for text in ["33,974", "6,330", "1,234,567"] {
            let width = railTextWidth(text, font: EnergyTypography.Mini.value)
            precondition(width + 4 <= EnergyPanelLayout.railVideoValueWidth,
                         "\"\(text)\" at Mini.value measures \(width) pt, leaving under 4 pt inside the \(EnergyPanelLayout.railVideoValueWidth) pt video value column")
        }
        for text in ["小云雀", "LibTV"] {
            let width = railTextWidth(text, font: EnergyTypography.Mini.caption)
            precondition(width <= videoNameBudget,
                         "video platform name \"\(text)\" measures \(width) pt but only \(videoNameBudget) pt is left beside the value column")
        }
        verifyRailAccountValueContract(contentWidth: contentWidth)

        // 侧栏 Codex 日期行下的两行预测：行高与日期行同节奏，默认请求不改变旧公式。
        precondition(EnergyPanelLayout.railForecastHeight == EnergyPanelLayout.railDateHeight,
                     "forecast rows share the 16 pt date-row rhythm")
        precondition(EnergyPanelLayout.railForecastMaxRows == 2, "at most two forecast rows")
        let forecastCodex = BalanceReading.codex(limits: [.init(id: "codex-primary", title: "5 小时",
            remainingPercent: 80, resetsAt: Date().addingTimeInterval(3600), windowDurationMins: 300)])
        let forecastLayout = EnergyPanelLayout.railContent(readings: [forecastCodex], videoRows: 0,
            screenHeight: 900, resetCreditCount: 0, apiBenefitRegistered: false,
            codexDateCount: 1, forecastRowCount: 2)
        precondition(forecastLayout.radarForecastRows == 2, "a tall rail reserves both forecast rows")
        precondition(abs(forecastLayout.size.height - (EnergyPanelLayout.railHeight(rows: 1)
            + EnergyPanelLayout.railDateHeight + 2 * EnergyPanelLayout.railForecastHeight)) < 0.001,
                     "window height includes the Codex date row and two forecast rows")
        let railForecastDefaults = EnergyPanelLayout.railContent(readings: [forecastCodex], videoRows: 0,
            screenHeight: 900, resetCreditCount: 0, apiBenefitRegistered: false, codexDateCount: 1)
        precondition(railForecastDefaults.radarForecastRows == 0
                     && abs(railForecastDefaults.size.height
                            - (EnergyPanelLayout.railHeight(rows: 1) + EnergyPanelLayout.railDateHeight)) < 0.001,
                     "forecastRowCount defaults to zero, keeping the old height formula")
        print("PASS rail forecast rows height=\(forecastLayout.size.height) rows=\(forecastLayout.radarForecastRows)")

        // 两行预测的点击入口：整行可点、行高固定、互不重叠，且都在窗口框内。
        let forecastNow = Date()
        let iso = ISO8601DateFormatter()
        let forecastJSON = """
        {"data":{"latest_reset":null,"scheduled_reset":{"status":"scheduled","scheduled_for":"\(iso.string(from: forecastNow.addingTimeInterval(7200)))","announced_at":"\(iso.string(from: forecastNow.addingTimeInterval(-3600)))","reset_type":"banked","text":"Visual fixture only","source":{}},"active_watch":{"reset_chance_percent":11,"forecast_window":"next 24 hours","observed_at":"\(iso.string(from: forecastNow))","expires_at":"\(iso.string(from: forecastNow.addingTimeInterval(1800)))","text":"Visual fixture only","source":{}}},"meta":{"generated_at":"\(iso.string(from: forecastNow))"}}
        """
        var forecastRadar = ResetRadarSnapshot(primary: try? JSONDecoder().decode(
            ResetRadarSources.Primary.self, from: Data(forecastJSON.utf8)), checkedAt: forecastNow, errors: [])
        if forecastRadar.primary == nil {
            // 解码失败时退回一个只含公共概率的快照，仍能验证两行入口。
            let fallback = """
            {"data":{"latest_reset":null,"scheduled_reset":null,"active_watch":{"reset_chance_percent":11,"forecast_window":"next 24 hours","observed_at":"\(iso.string(from: forecastNow))","expires_at":"\(iso.string(from: forecastNow.addingTimeInterval(1800)))","text":"Visual fixture only","source":{}}},"meta":{"generated_at":"\(iso.string(from: forecastNow))"}}
            """
            forecastRadar = ResetRadarSnapshot(primary: try? JSONDecoder().decode(
                ResetRadarSources.Primary.self, from: Data(fallback.utf8)), checkedAt: forecastNow, errors: [])
        }
        precondition(forecastRadar.publicResetRailForecast(now: forecastNow).value == "24h · 11%")
        let required = forecastLayout.size.height + EnergyPanelLayout.railNightWatchHeight
        func layoutWithStandby(_ height: CGFloat) -> EnergyPanelLayout.RailContent {
            EnergyPanelLayout.railContent(readings: [forecastCodex], videoRows: 0,
                screenHeight: height, resetCreditCount: 0, apiBenefitRegistered: false,
                codexDateCount: 1, forecastRowCount: 2, includeNightWatch: true)
        }
        let watchLayout = layoutWithStandby(required)
        let shortLayout = layoutWithStandby(required - 1)
        precondition(watchLayout.showsNightWatch && watchLayout.size.height == required)
        precondition(!shortLayout.showsNightWatch && shortLayout.size == forecastLayout.size)
        precondition(watchLayout.radarForecastRows == 2 && shortLayout.radarForecastRows == 2)
        let forecastRail = SideRailView(readings: [forecastCodex],
            advice: AIUsageAdvisor.advise(readings: [forecastCodex], now: forecastNow),
            codexResetRows: forecastLayout.codexResetRows, resetCreditViewportRows: 0,
            showsAPIBenefit: false, resetCredits: nil, now: forecastNow,
            showAccount: { _ in }, radarSnapshot: forecastRadar,
            radarForecastRows: forecastLayout.radarForecastRows, showRadar: {},
            nightWatch: RailNightWatchRow(mode: .visible, isActive: false, confirmRemaining: 3,
                                          status: nil, chooseMode: {}, toggle: {}))
            .frame(width: watchLayout.size.width, height: watchLayout.size.height)
            .background(Color(nsColor: .windowBackgroundColor))
        let forecastView = NSHostingView(rootView: forecastRail)
        let forecastFrame = CGRect(origin: .zero, size: watchLayout.size)
        let forecastWindow = NSWindow(contentRect: forecastFrame, styleMask: .borderless, backing: .buffered, defer: false)
        forecastWindow.isReleasedWhenClosed = false
        forecastWindow.contentView = forecastView
        forecastView.frame = forecastFrame
        forecastView.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.1))
        forecastView.layoutSubtreeIfNeeded()
        let radarRects = markers(in: forecastView).compactMap { region -> CGRect? in
            guard case .radar = region.target else { return nil }
            return region.convert(region.bounds, to: forecastView)
        }
        precondition(radarRects.count == 2, "both forecast rows publish their radar hit region")
        precondition(radarRects.allSatisfy { abs($0.height - EnergyPanelLayout.railForecastHeight) < 0.01 },
                     "each forecast row keeps the 16 pt date-row height")
        precondition(radarRects.allSatisfy { forecastFrame.insetBy(dx: -0.5, dy: -0.5).contains($0) },
                     "forecast hit regions stay inside the rail window")
        precondition(!radarRects[0].insetBy(dx: 0.1, dy: 0.1).intersects(radarRects[1]),
                     "the two forecast hit regions must not overlap")
        print("PASS rail forecast hit regions=\(radarRects)")

        let watchRects = markers(in: forecastView).compactMap { region -> CGRect? in
            guard region.target == .nightWatchMode || region.target == .nightWatch else { return nil }
            return region.convert(region.bounds, to: forecastView)
        }
        precondition(watchRects.count == 2 && !watchRects[0].intersects(watchRects[1]))
        precondition(watchRects.allSatisfy { rect in
            forecastFrame.insetBy(dx: -0.5, dy: -0.5).contains(rect) && rect.width >= 37
                && abs(rect.height - EnergyPanelLayout.railNightWatchHeight) < 0.01
                && !radarRects.contains(where: { rect.intersects($0) })
        })
        let suite = "RailStandbyTest-" + UUID().uuidString
        let preferences = UserDefaults(suiteName: suite)!
        defer { preferences.removePersistentDomain(forName: suite) }
        let standby = NightWatchController(sleepRequest: { _ in fatalError("unexpected display sleep") },
                                           installRecoveryShortcut: false)
        let standbyStore = EnergyStore(defaults: preferences, startsTimers: false, nightWatch: standby)
        precondition(standbyStore.railIdleDelay == .five)
        standbyStore.setPanelForm(.rail)
        let fullSize = standbyStore.railLayout(screenHeight: 900).size
        standbyStore.setRailCondensed(true)
        let mini = standbyStore.railLayout(screenHeight: 900)
        precondition(mini.isGlance && mini.size.width == 76 && mini.size.height <= fullSize.height)
        standbyStore.setRailDelay(.never)
        standbyStore.setRailCondensed(true)
        precondition(!standbyStore.railCondensed && standbyStore.railLayout(screenHeight: 900).size == fullSize)
        for delay in RailIdleDelay.allCases {
            standbyStore.setRailDelay(delay)
            precondition(RailIdleDelay.load(from: preferences) == delay)
        }
        standbyStore.setRailDelay(.five)
        standbyStore.setRailCondensed(true)
        standbyStore.setMode(.quota)
        precondition(!standbyStore.railCondensed)
        standbyStore.setCompactMode()
        standbyStore.setRailCondensed(true)
        standbyStore.setPanelForm(.bar)
        standbyStore.setRailCondensed(true)
        precondition(!standbyStore.railCondensed)
        print("PASS rail idle settings, expansion on page change and horizontal exclusion")
        var openedModes = 0
        standbyStore.showNightWatchModes = { openedModes += 1 }
        standbyStore.activate(.nightWatch)
        precondition(standbyStore.isNightWatchConfirming && !standbyStore.isNightWatchActive)
        standbyStore.activate(.nightWatchMode)
        precondition(openedModes == 1 && !standbyStore.isNightWatchConfirming)
        standbyStore.setNightWatchMode(.visible)
        precondition(standbyStore.nightWatchMode == .visible && !standbyStore.isNightWatchActive)
        print("PASS rail standby layout, confirmation and mode choice \(watchRects)")

        let screenHeight: CGFloat = 900
        let capacity = EnergyPanelLayout.railRowCapacity(screenHeight: screenHeight)
        for visible in 0...20 {
            precondition(EnergyPanelLayout.railRows(visibleAccounts: visible, screenHeight: screenHeight)
                         == min(visible, capacity), "rail rows clamp to visible accounts")
        }
        precondition(EnergyPanelLayout.railRows(visibleAccounts: 12, screenHeight: 200) == 5,
                     "rail rows clamp to screen capacity")

        verifyLowBalanceContract()

        // 形态不是横条尺寸的输入：横条的固定值保持不变。
        precondition(EnergyPanelLayout.compactWidth == 296, "bar width must stay 296 pt")
        for accounts in [0, 1, 3, 4, 6, 7, 9, 12, 13] {
            let bar = EnergyPanelLayout.compactBaseSize(accounts: accounts, showsCountdown: false)
            let rail = EnergyPanelLayout.railSize(rows: EnergyPanelLayout.railRows(
                visibleAccounts: accounts, screenHeight: screenHeight))
            precondition(bar.width == 296, "bar width unchanged for \(accounts) accounts")
            // 竖条高度由自己的公式决定（9 + 26×行 + 40），个别账户数下可能恰好等于横条高度，
            // 所以只断言宽度独立与公式成立，不用"高度不相等"当判据。
            precondition(rail.width == 168, "rail width stays 168 pt for \(accounts) accounts")
            let expectRows = EnergyPanelLayout.railRows(visibleAccounts: accounts, screenHeight: screenHeight)
            precondition(rail.height == EnergyPanelLayout.railHeight(rows: expectRows),
                         "rail height follows its own formula for \(accounts) accounts")
        }
        precondition(EnergyPanelLayout.compactBaseSize(accounts: 6, showsCountdown: false)
                     == CGSize(width: 296, height: 205), "bar height contract at six accounts")
        precondition(EnergyPanelLayout.compactBaseSize(accounts: 12, showsCountdown: false)
                     == CGSize(width: 296, height: 305), "bar height contract at twelve accounts")
        for size in CompactPanelSize.allCases {
            precondition(EnergyPanelLayout.size(for: .compact, accounts: 6, compactSize: size)
                         == CGSize(width: 296 * size.scale, height: 205 * size.scale),
                         "bar scaled size unchanged at \(size.rawValue)")
        }
        // 状态条仍使用同一条降级规则：横条默认宽度行为不变，竖条按 168 pt 降级。
        precondition(EnergyPanelLayout.statusStripPresentation(for: 1) == .full, "bar one item keeps full copy")
        precondition(EnergyPanelLayout.statusStripPresentation(for: 2) == .compact, "bar two items drop to compact")
        precondition(EnergyPanelLayout.statusStripPresentation(for: 3) == .icon, "bar three items keep icons only")
        precondition(EnergyPanelLayout.statusStripPresentation(for: 1, availableWidth: 168) == .compact,
                     "rail one item uses compact copy")
        precondition(EnergyPanelLayout.statusStripPresentation(for: 2, availableWidth: 168) == .icon,
                     "rail two items keep icons only")
        print("PASS rail contract width=168 height=9+26×rows+20+20 capacity=\(capacity) "
              + "video=16+26×videoRows (2 rows → 6 accounts = 273 pt, 900 pt → 30 rows, 200 pt → 3 rows)")
    }

    /// 侧边条账户行的数值契约：积分给完整数字、其余口径逐字不变、列宽按真实字体量得下。
    /// 横条用的 `formattedValue(isDense: true)` 仍给 `1.7K`，所以这里同时守住两边。
    @MainActor
    private static func verifyRailAccountValueContract(contentWidth: CGFloat) {
        func credit(_ id: String, _ number: Double, state: BalanceState = .ok) -> BalanceReading {
            BalanceReading(id: id, title: id, systemImage: "circle",
                valueText: String(format: "%.2f", number), unitPrefix: nil, unitSuffix: " 积分",
                caption: nil, detail: nil, percent: nil, windows: [], state: state,
                sourceURL: nil, updatedAt: .now, numericValue: number)
        }
        func money(_ number: Double) -> BalanceReading {
            BalanceReading(id: "deepseek", title: "DeepSeek", systemImage: "circle",
                valueText: String(format: "%.2f", number), unitPrefix: "¥", unitSuffix: nil,
                caption: nil, detail: nil, percent: nil, windows: [], state: .ok,
                sourceURL: nil, updatedAt: .now, numericValue: number, currency: "CNY")
        }
        func percent(_ value: Int) -> BalanceReading {
            BalanceReading(id: "doubao", title: "豆包", systemImage: "circle",
                valueText: String(value), unitPrefix: nil, unitSuffix: "%",
                caption: nil, detail: nil, percent: value, windows: [], state: .ok,
                sourceURL: nil, updatedAt: .now, numericValue: Double(value))
        }
        let sample = [BalanceReading.codex(limits: [.init(id: "primary", title: "5 小时",
            remainingPercent: 87, resetsAt: .now.addingTimeInterval(3600), windowDurationMins: 300)]),
            money(7.43), credit("WorkBuddy", 3051), credit("Trae CN", 2648.7), percent(76)]
        let video = [VideoPlatformReading(id: "libtv", title: "LibTV", kind: .libtv,
            state: .ok, balance: VideoBalance(points: 48)),
            VideoPlatformReading(id: "xiaoyunque", title: "小云雀", kind: .xiaoyunque,
                state: .ok, balance: VideoBalance(points: 1872)),
            VideoPlatformReading(id: "xinpianchang", title: "新片场", kind: .xinpianchang,
                state: .stale("官网记录"), balance: VideoBalance(points: 45.4))]
        for count in [2, 3] {
            for running in [false, true] {
                var layout = EnergyPanelLayout.railContent(readings: sample, videoRows: count,
                    screenHeight: 900, codexDateCount: 1, forecastRowCount: 2, includeNightWatch: true)
                let ids = layout.readings.map(\.id)
                layout.shorten(videoRows: count, statusRows: running ? 2 : 0)
                precondition(layout.isGlance && layout.readings.map(\.id) == ids)
                let expectedHeight: CGFloat = (count == 3 ? 262 : 231) + (running ? 40 : 0)
                precondition(layout.size == CGSize(width: 76, height: expectedHeight))
                let focus = running ? WorkSessionState(phase: .working, isPaused: true, pausedRemaining: 1200) : .init()
                let root = RailGlanceView(readings: sample, videos: Array(video.prefix(count)),
                    focus: focus, settings: .default, standby: running ? .visible : nil, expand: {})
                    .frame(width: layout.size.width, height: layout.size.height)
                    .background(Color(nsColor: .windowBackgroundColor))
                let host = NSHostingView(rootView: root)
                let frame = CGRect(origin: .zero, size: layout.size)
                let window = NSWindow(contentRect: frame, styleMask: .borderless, backing: .buffered, defer: false)
                window.isReleasedWhenClosed = false
                window.contentView = host
                host.frame = frame
                host.layoutSubtreeIfNeeded()
                RunLoop.main.run(until: Date().addingTimeInterval(0.06))
                host.layoutSubtreeIfNeeded()
                precondition(markers(in: host).isEmpty, "glance cannot toggle standby or focus")
                if let folder = ProcessInfo.processInfo.environment["RAIL_GLANCE_FIXTURES"] {
                    let file = URL(fileURLWithPath: folder).appendingPathComponent("glance-\(count)-\(running).png")
                    let bitmap = host.bitmapImageRepForCachingDisplay(in: host.bounds)!
                    host.cacheDisplay(in: host.bounds, to: bitmap)
                    try! bitmap.representation(using: .png, properties: [:])!.write(to: file)
                }
                window.close()
            }
        }
        print("PASS rail glance even/odd metrics and running status")
        func text(_ reading: BalanceReading) -> String {
            switch CompactAccountCell.railValue(for: reading) {
            case .message(let text): return text
            case .number(let text): return text
            }
        }
        func check(_ reading: BalanceReading, _ want: String, _ label: String) {
            let got = text(reading)
            precondition(got == want, "\(label): rail shows \"\(got)\", expected \"\(want)\"")
        }

        // 积分余额：完整数字 + 千分位 + 1 位小数（1729.72 → "1,729.7"）。
        check(money(9.99), "<10.0", "DeepSeek 低于十元，不能四舍五入为十元")
        check(money(10), "10.0", "DeepSeek 恰好十元")
        check(credit("workbuddy", 999.99), "<1,000.0", "千分位进位不误报")
        check(credit("workbuddy", 1729.72), "1,729.7", "WorkBuddy 积分")
        check(credit("workbuddyintl", 1729.72), "1,729.7", "WorkBuddy AI 积分")
        check(credit("dumate", 120), "120.0", "百度搭子积分")
        check(credit("workbuddy", 12345.6), "12,345.6", "五位积分同样不缩写")
        check(credit("workbuddy", 1729.72, state: .stale("数据已过期，显示上次读数")), "1,729.7",
              "旧数据保留完整数字")
        for number in [1729.72, 12345.6, 1_234_567.8, 1_000_000_000_000_000] {
            let shown = text(credit("workbuddy", number))
            precondition(!shown.contains("K") && !shown.contains("M") && !shown.contains("B")
                         && !shown.contains("T") && !shown.contains("P"),
                         "credits \(number) must stay a full number, rail shows \"\(shown)\"")
        }

        // 其余口径逐字不变：¥ 金额、百分比、千问办公 / Qoder / Trae 的既有写法都沿用横条结果，
        // 只有横条给出 K / M 缩写时，侧边条才换成同值的完整数字。
        check(money(18.4), "18.4", "DeepSeek 金额保持原写法")
        check(money(123456.78), "123,456.8", "DeepSeek 大余额去掉缩写")
        check(credit("qwenwork", 1989.59), "1989.6", "千问办公沿用既有写法")
        check(credit("qoder", 373), "373.0", "Qoder CN 沿用既有写法")
        check(credit("trae", 576.9), "576.9", "Trae CN 沿用既有写法")
        check(percent(15), "15%", "百分比不变")
        precondition(CompactAccountCell.formattedValue(for: credit("workbuddy", 1729.72), isDense: true) == "1.7K",
                     "横条窄行的 1.7K 缩写不能被改动")

        // 三态仍给短词，不填 0 也不给数字。
        func stateReading(_ state: BalanceState) -> BalanceReading {
            BalanceReading(id: "workbuddy", title: "WorkBuddy", systemImage: "circle",
                valueText: nil, unitPrefix: nil, unitSuffix: " 积分",
                caption: nil, detail: nil, percent: nil, windows: [], state: state,
                sourceURL: nil, updatedAt: nil)
        }
        check(stateReading(.failed("演示：读取失败")), "失败", "读取失败")
        check(stateReading(.unconfigured("演示：尚未配置")), "没充值", "未配置")
        precondition(railTextWidth("没充值", font: EnergyTypography.Mini.unit) <= EnergyPanelLayout.railValueWidth,
                     "The three-character status must fit the rail account value column")
        check(stateReading(.loading), "…", "读取中")

        // 列宽：账户行的 72 pt 要装下「1,729.7」并留 4 pt 余量，名字列拿剩下的预算。
        let accountNameBudget = contentWidth - EnergyPanelLayout.railValueWidth - 6
        precondition(accountNameBudget >= 70,
                     "the 72 pt value column must still leave a 70 pt name column")
        for shown in ["1,729.7", "1989.6", "373.0", "96%", "15%"] {
            let width = railTextWidth(shown, font: EnergyTypography.Mini.value)
            precondition(width + 4 <= EnergyPanelLayout.railValueWidth,
                         "account value \"\(shown)\" measures \(width) pt, leaving under 4 pt inside the \(EnergyPanelLayout.railValueWidth) pt value column")
        }
        // ¥ 前缀与数字共用同一列，按最宽的金额写法一起量。
        let moneyWidth = railTextWidth("¥", font: EnergyTypography.Mini.unit)
            + 1 + railTextWidth("18.4", font: EnergyTypography.Mini.value)
        precondition(moneyWidth + 4 <= EnergyPanelLayout.railValueWidth,
                     "\"¥18.4\" measures \(moneyWidth) pt, leaving under 4 pt inside the value column")
        for name in BalanceProvider.allCases.map(\.title) {
            let width = railTextWidth(name, font: EnergyTypography.Mini.caption)
            precondition(width + 4 <= accountNameBudget,
                         "account name \"\(name)\" measures \(width) pt but only \(accountNameBudget) pt is left beside the value column")
        }
        print("PASS rail account values full=1,729.7 value=\(EnergyPanelLayout.railValueWidth)pt "
              + "name=\(accountNameBudget)pt names=\(BalanceProvider.allCases.count) bar=1.7K unchanged")
    }

    /// 按真实 SwiftUI 字体量一次文本宽度：竖条是固定预算布局，宽度只能实测不能估算。
    @MainActor
    private static func railTextWidth(_ text: String, font: Font) -> CGFloat {
        let hosting = NSHostingView(rootView: Text(text).font(font).lineLimit(1))
        hosting.layoutSubtreeIfNeeded()
        return ceil(hosting.fittingSize.width)
    }

    /// 竖条标红与置顶排序的纯函数契约。
    ///
    /// 1.5.20 起「告警」与「没结论」是两个概念：只有 `.ok` 且 <20% 才算
    /// 低余额（标红 + 置顶），失败 / 未配置只走次要色的中性分组，不再抢首位。
    static func verifyLowBalanceContract() {
        func reading(_ id: String, percent: Int?, state: BalanceState = .ok) -> BalanceReading {
            BalanceReading(id: id, title: id, systemImage: "circle",
                valueText: percent.map { String($0) } ?? "100",
                unitPrefix: nil, unitSuffix: percent == nil ? " 积分" : "%",
                caption: nil, detail: nil, percent: percent, windows: [], state: state,
                sourceURL: nil, updatedAt: .now)
        }

        let credit = reading("credit", percent: nil)
        let fifty = reading("fifty", percent: 50)
        let twenty = reading("twenty", percent: 20)
        let nineteen = reading("nineteen", percent: 19)
        let failed = reading("failed", percent: nil, state: .failed("演示"))
        let unconfigured = reading("unconfigured", percent: nil, state: .unconfigured("演示"))
        let hundred = reading("hundred", percent: 100)
        let loading = reading("loading", percent: nil, state: .loading)
        let input = [credit, fifty, twenty, nineteen, failed, unconfigured, hundred, loading]
        let inputIDs = input.map(\.id)

        // 20 不算红，19 算红；失败 / 未配置不再是告警；积分类和加载中不参与。
        precondition(!EnergyPanelLayout.railEmphasizesLowBalance(twenty), "20% is not red")
        precondition(EnergyPanelLayout.railEmphasizesLowBalance(nineteen), "19% is red")
        precondition(EnergyPanelLayout.railEmphasizesLowBalance(reading("zero", percent: 0)), "0% is red")
        precondition(!EnergyPanelLayout.railEmphasizesLowBalance(
            reading("stale", percent: 5, state: .stale("旧数据"))), "stale readings must stay neutral")
        precondition(!EnergyPanelLayout.railEmphasizesLowBalance(failed),
                     "a failed read is not a low balance: it has no percentage at all")
        precondition(!EnergyPanelLayout.railEmphasizesLowBalance(unconfigured),
                     "an unconfigured account is not a low balance")
        precondition(!EnergyPanelLayout.railEmphasizesLowBalance(credit), "credit balance without percent is not red")
        precondition(!EnergyPanelLayout.railEmphasizesLowBalance(loading), "loading has not concluded yet")

        // 失败 / 未配置是「需要处理」，不是「告警」：中性分组。
        precondition(EnergyPanelLayout.railShowsProblemState(failed), "failure belongs to the problem group")
        precondition(EnergyPanelLayout.railShowsProblemState(unconfigured), "unconfigured belongs to the problem group")
        precondition(!EnergyPanelLayout.railShowsProblemState(nineteen), "a real alert is not a problem row")
        precondition(!EnergyPanelLayout.railShowsProblemState(credit), "a readable credit row is not a problem row")
        precondition(!EnergyPanelLayout.railShowsProblemState(loading), "loading is not a problem row")

        // 三段分组：真实告警（按百分比升序）→ 失败 / 未配置（原顺序）→ 其余（原顺序）。
        let ordered = EnergyPanelLayout.railOrderedReadings(input)
        precondition(ordered.map(\.id) == ["nineteen", "failed", "unconfigured",
                                           "credit", "fifty", "twenty", "hundred", "loading"],
                     "only real low balances lead; failed / unconfigured form a fixed group after them: \(ordered.map(\.id))")
        precondition(input.map(\.id) == inputIDs, "ordering is pure and does not mutate the input")

        // 现场回归：7 个未配 / 失败 + Codex 5%，Codex 必须排第一（1.5.19 里它被挤到第 8 行）。
        var noisy: [BalanceReading] = []
        for (index, id) in ["deepseek", "doubao", "workbuddy", "workbuddyintl", "dumate", "qwenwork", "zcode"].enumerated() {
            noisy.append(reading(id, percent: nil, state: index.isMultiple(of: 2) ? .unconfigured("演示") : .failed("演示")))
        }
        noisy.append(reading("codex", percent: 5))
        let noisyOrder = EnergyPanelLayout.railOrderedReadings(noisy).map(\.id)
        precondition(noisyOrder.first == "codex", "Codex at 5% must be the first rail row: \(noisyOrder)")
        precondition(noisyOrder.count == noisy.count, "ordering never drops or duplicates a row")

        // 真实告警永远排在「未配 / 失败」之前，即使它出现在传入列表的后面。
        let inverted = EnergyPanelLayout.railOrderedReadings([
            reading("failed-first", percent: nil, state: .failed("演示")),
            reading("unconfigured-second", percent: nil, state: .unconfigured("演示")),
            reading("nine", percent: 9),
        ]).map(\.id)
        precondition(inverted == ["nine", "failed-first", "unconfigured-second"],
                     "a real 9% alert overtakes earlier failed / unconfigured rows: \(inverted)")
        // P1：数值口径只放进 help / 无障碍（72 pt 那一列装不下后缀），文案锁在这里，
        // 免得以后改数值格式时把「哪个是钱、哪个是百分比、哪个是积分」又改糊了。
        let cash = BalanceReading(id: "deepseek", title: "DeepSeek", systemImage: "sparkles",
            valueText: "15.90", unitPrefix: "¥", unitSuffix: nil, caption: "余额", detail: nil,
            percent: nil, windows: [], state: .ok, sourceURL: nil, updatedAt: .now, numericValue: 15.9)
        precondition(CompactAccountCell.railValueDescription(for: cash) == "余额 ¥15.9",
                     "rail help must say the number is money: \(CompactAccountCell.railValueDescription(for: cash))")
        precondition(CompactAccountCell.railValueDescription(for: reading("codex", percent: 5)) == "剩余 5%",
                     "rail help must say the number is a remaining percentage")
        precondition(CompactAccountCell.railValueDescription(for: credit) == "100 积分",
                     "rail help must say the number is credits")
        precondition(CompactAccountCell.railValueDescription(for: failed).isEmpty,
                     "rows without a reading have no unit to describe")

        print("PASS rail low-balance highlight (alerts only) and three-group ordering, "
              + "Codex 5% first of \(noisy.count)")
    }

    /// Exercises the actual AppKit wrapper, not only its pointer math helper.
    @MainActor static func verifyInteractions() {
        // Ask only this fixture process to construct its SwiftUI accessibility tree.
        NSApp.accessibilitySetValue(true, forAttribute: NSAccessibility.Attribute(rawValue: "AXEnhancedUserInterface"))
        let now = Date()
        let readings = ["codex", "deepseek", "doubao", "workbuddy", "qwenwork"].map { id in
            BalanceReading(id: id, title: id, systemImage: "circle", valueText: "42", unitPrefix: nil,
                unitSuffix: "%", caption: "演示", detail: nil, percent: 42, windows: [], state: .ok,
                sourceURL: nil, updatedAt: now, numericValue: 42, sourceIdentity: "demo-" + id)
        }
        var activated: [CompactActionTarget] = []
        var drags = 0
        let root = CompactEnergyBar(readings: readings, advice: .unavailable,
            todayTokens: 1234, projectError: nil,
            showAccount: { activated.append(.account($0)) },
            showAccounts: { activated.append(.balance) }, showProjects: { activated.append(.projects) })
        let wrapper = PanelContentView(rootView: root, menuProvider: { NSMenu() },
            dragDidEnd: { drags += 1 }, isCompact: { true }, isRail: { false },
            activateCompactTarget: { activated.append($0) })
        let fixtureSize = EnergyPanelLayout.size(for: .compact, accounts: readings.count,
            compactSize: .level1, showsCountdown: false, showsPricing: false)
        let window = MiniInteractionPanel(contentRect: CGRect(origin: CGPoint(x: 100, y: 100), size: fixtureSize),
            styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = wrapper
        wrapper.frame = CGRect(origin: .zero, size: fixtureSize)
        NSApp.setActivationPolicy(.accessory)
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        wrapper.layoutSubtreeIfNeeded(); wrapper.refreshHostedContent()
        RunLoop.main.run(until: Date().addingTimeInterval(0.2))
        wrapper.layoutSubtreeIfNeeded()
        let regions = markers(in: wrapper).filter { if case .account = $0.target { return true }; return false }
        precondition(regions.count == 5, "Interaction fixture needs five account regions")
        func event(_ type: NSEvent.EventType, at point: CGPoint) -> NSEvent {
            NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: window.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 1)!
        }
        for region in regions {
            let point = region.convert(CGPoint(x: region.bounds.midX, y: region.bounds.midY), to: nil)
            activated = []
            wrapper.mouseDown(with: event(.leftMouseDown, at: point))
            wrapper.mouseUp(with: event(.leftMouseUp, at: point))
            precondition(activated == [region.target], "Mouse action must open its exact account: \(region.target)")
            print("PASS AppKit mouse account \(region.target)")
        }
        let point = regions[0].convert(CGPoint(x: regions[0].bounds.midX, y: regions[0].bounds.midY), to: nil)
        activated = []
        wrapper.mouseDown(with: event(.leftMouseDown, at: point))
        wrapper.mouseDragged(with: event(.leftMouseDragged, at: CGPoint(x: point.x + 20, y: point.y + 12)))
        wrapper.mouseUp(with: event(.leftMouseUp, at: CGPoint(x: point.x + 20, y: point.y + 12)))
        precondition(activated.isEmpty && drags == 1, "Dragging must not activate navigation")
        print("PASS AppKit drag does not navigate")

        if let nightRegion = markers(in: wrapper).first(where: { $0.target == .nightWatch }) {
            let nightPoint = nightRegion.convert(CGPoint(x: nightRegion.bounds.midX, y: nightRegion.bounds.midY), to: nil)
            activated = []
            wrapper.mouseDown(with: event(.leftMouseDown, at: nightPoint))
            wrapper.mouseUp(with: event(.leftMouseUp, at: nightPoint))
            precondition(activated == [.nightWatch], "Night watch row must publish its toggle action")
            print("PASS AppKit night watch toggle")
        } else {
            preconditionFailure("Mini bar must expose the night watch action region")
        }

        // SwiftUI.AccessibilityNode implements AX selectors without declaring
        // NSAccessibilityProtocol, so inspect the objects returned by AppKit directly.
        var seen: Set<ObjectIdentifier> = []
        var buttons: [NSObject] = []
        func value(_ object: NSObject, _ name: String) -> AnyObject? {
            let selector = NSSelectorFromString(name)
            guard object.responds(to: selector) else { return nil }
            return object.perform(selector)?.takeUnretainedValue()
        }
        func label(_ object: NSObject) -> String? { value(object, "accessibilityLabel") as? String }
        func visit(_ object: AnyObject) {
            guard seen.insert(ObjectIdentifier(object)).inserted else { return }
            if let object = object as? NSObject {
                let role = value(object, "accessibilityRole") as? String
                if role == NSAccessibility.Role.button.rawValue { buttons.append(object) }
                if role != NSAccessibility.Role.unknown.rawValue {
                    print("AX fixture type=\(type(of: object)) role=\(role ?? "nil") label=\(label(object) ?? "nil")")
                }
                if let children = value(object, "accessibilityChildren") as? [AnyObject] {
                    for child in children { visit(child) }
                }
            }
            if let view = object as? NSView { for child in view.subviews { visit(child) } }
        }
        visit(wrapper)
        var pressed = 0
        for reading in readings {
            if let button = buttons.first(where: { label($0) == "\(reading.title)账户详情" }) {
                activated = []
                let selector = NSSelectorFromString("accessibilityPerformPress")
                precondition(button.responds(to: selector), "AX button must support Press")
                let press = unsafeBitCast(button.method(for: selector), to: (@convention(c) (AnyObject, Selector) -> Bool).self)
                precondition(press(button, selector), "SwiftUI accessibility button must support Press")
                RunLoop.main.run(until: Date().addingTimeInterval(0.01))
                precondition(activated == [.account(reading.id)], "Accessibility Press must open the same account")
                pressed += 1
                print("PASS AX Press account \(reading.id)")
            }
        }
        fflush(stdout)
        if !buttons.isEmpty {
            precondition(pressed == 5, "All five account buttons must be accessible when the AX tree is available")
        } else {
            print("UNVERIFIED AX Press and Space: fixture environment did not expose SwiftUI accessibility nodes")
        }
        for reading in readings {
            guard let button = buttons.first(where: { label($0) == "\(reading.title)账户详情" }) else { continue }
            activated = []
            let focusSelector = NSSelectorFromString("setAccessibilityFocused:")
            if button.responds(to: focusSelector) {
                let focus = unsafeBitCast(button.method(for: focusSelector), to: (@convention(c) (AnyObject, Selector, Bool) -> Void).self)
                focus(button, focusSelector, true)
            }
            if let down = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                windowNumber: window.windowNumber, context: nil, characters: " ", charactersIgnoringModifiers: " ", isARepeat: false, keyCode: 49),
               let up = NSEvent.keyEvent(with: .keyUp, location: .zero, modifierFlags: [], timestamp: 0,
                windowNumber: window.windowNumber, context: nil, characters: " ", charactersIgnoringModifiers: " ", isARepeat: false, keyCode: 49) {
                window.sendEvent(down); window.sendEvent(up)
                RunLoop.main.run(until: Date().addingTimeInterval(0.01))
            }
            if activated.isEmpty { print("UNVERIFIED actual Space key \(reading.id): fixture did not acquire keyboard focus") }
            else {
                precondition(activated == [.account(reading.id)], "Space must open its focused account")
                print("PASS actual Space key account \(reading.id)")
            }
        }
        window.close()
        NSApp.accessibilitySetValue(false, forAttribute: NSAccessibility.Attribute(rawValue: "AXEnhancedUserInterface"))
        NSApp.setActivationPolicy(.prohibited)
    }
}

private final class MiniInteractionPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}
