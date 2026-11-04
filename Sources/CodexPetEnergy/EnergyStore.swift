import Combine
import Foundation

@MainActor
final class EnergyStore: ObservableObject {
    @Published private(set) var quotas = AccountQuotaReadings.unavailable
    @Published private(set) var quotaLimits: [QuotaLimitReading] = []
    @Published private(set) var resetCredits: RateLimitResetCreditsSummary?
    @Published private(set) var projects: [ProjectUsageReading] = []
    @Published private(set) var hasLoadedProjects = false
    @Published private(set) var mode: EnergyPanelMode = .compact
    /// Account shown on the 账户 page; the 总览 table switches it before jumping in.
    @Published private(set) var selectedAccountID: String
    @Published private(set) var lastQuotaUpdate: Date?
    @Published private(set) var lastProjectUpdate: Date?
    @Published private(set) var isRefreshing = false
    @Published private(set) var isRefreshingProjects = false
    @Published private(set) var quotaRefreshError: String?
    @Published private(set) var projectRefreshError: String?

    @Published private(set) var balances: [BalanceReading] = BalanceProvider.allCases.map { $0.placeholder() }
    @Published private(set) var isRefreshingBalances = false
    @Published private(set) var balanceRefreshError: String?
    @Published private(set) var lastBalanceUpdate: Date?
    @Published private(set) var hasLoadedBalances = false

    /// 今日用量（本机差值累计，见 DailyUsage.swift）。
    @Published private(set) var todayUsage = TodayUsageSnapshot.empty
    private var dailyUsageLedger: DailyUsageLedger
    private let defaults: UserDefaults
    private let grokResetTracker: GrokResetTracker
    @Published private(set) var clockNow: Date
    @Published private(set) var refreshingBalanceIDs: Set<String> = []
    private var clockTimer: AnyCancellable?
    private var lastQuotaAttempt: Date?
    private let startsTimers: Bool

    /// Accounts whose desktop client is currently open (豆包 / WorkBuddy /
    /// 千问办公 / Qoder CN / Trae CN).
    @Published private(set) var runningClientIDs: Set<String> = []
    /// Whether the compact bar hides accounts that are not in use. Persisted in
    /// UserDefaults; the balance page always keeps the full list.
    @Published private(set) var autoHideInactiveAccounts: Bool
    /// Account ids removed from the compact bar by the current policy.
    @Published private(set) var hiddenBalanceIDs: Set<String> = []

    /// AI 24小时待命：保持电脑运行，熄屏模式允许显示器休眠；锁屏由系统决定。
    @Published private(set) var nightWatchMode: NightWatchMode = .dark
    private static let nightWatchModeKey = "energy-night-watch-mode"
    @Published private(set) var isNightWatchActive = false
    @Published private(set) var nightWatchStartedAt: Date?
    /// Mini 条的两次点击确认态：第一次点击进入，3 秒内再点才真正切换。
    @Published private(set) var isNightWatchConfirming = false
    /// 确认态剩余秒数，驱动 Mini 行的倒计时；归零即自动取消。
    @Published private(set) var nightWatchConfirmRemaining = 0
    /// 因低电量自动关闭后的提示文案，保留十分钟。
    @Published private(set) var nightWatchNoticeText: String?
    private var nightWatchNoticeUntil: Date?
    private var lastNightWatchAutoStop: Date?
    private var nightWatchConfirmTask: Task<Void, Never>?
    private let nightWatch: NightWatchController

    /// 专注倒计时：工作 45 分钟 → 休息 5 分钟，到点响铃并弹出休息提醒。
    @Published private(set) var focusState = WorkSessionState()
    @Published private(set) var focusSettings = WorkSessionSettings.default
    /// Mini 条是否保留专注行。默认显示，可在「更多」关闭。
    @Published private(set) var showsFocusRow: Bool
    private let workSession: WorkSessionController

    @Published private(set) var radarSnapshot: ResetRadarSnapshot?
    @Published private(set) var isRefreshingRadar = false
    @Published private(set) var showsResetCountdown = false
    /// 模型榜（OpenRouter 全量 + 四榜计算；抓取失败保留缓存快照）。
    @Published private(set) var leaderboardSnapshot: LeaderboardSnapshot?
    @Published private(set) var isRefreshingLeaderboard = false
    @Published private(set) var leaderboardError: String?
    /// 资讯（公开 RSS 头条；失败保留缓存快照）。
    @Published private(set) var newsSnapshot: NewsSnapshot?
    @Published private(set) var isRefreshingNews = false
    @Published private(set) var newsError: String?
    /// 「情报」页上次停留的子页，切走再切回时恢复。
    @Published private(set) var lastIntelMode: EnergyPanelMode
    static let lastIntelModeDefaultsKey = "energy-last-intel-mode"
    /// Local price snapshot; recomputed from the built-in catalog on every clock tick.
    @Published private(set) var pricingSnapshot: PricingSnapshot
    /// Whether the compact bar keeps the cost-light row. Missing preference means on.
    @Published private(set) var showsPricingRow: Bool
    static let pricingRowDefaultsKey = "energy-pricing-row-enabled"
    private var countdownVisibilityTimer: AnyCancellable?
    func beginRadarRefresh() { isRefreshingRadar = true }
    func applyRadar(_ snapshot: ResetRadarSnapshot) {
        radarSnapshot = snapshot
        isRefreshingRadar = false
        updateCountdownVisibility()
        if startsTimers, showsResetCountdown, countdownVisibilityTimer == nil {
            countdownVisibilityTimer = Timer.publish(every: 1, on: .main, in: .common)
                .autoconnect().sink { [weak self] now in self?.updateCountdownVisibility(now: now) }
        }
    }

    func updateCountdownVisibility(now: Date = .now) {
        let visible = radarSnapshot?.countdownTarget(now: now) != nil
        if showsResetCountdown != visible { showsResetCountdown = visible }
        if !visible { countdownVisibilityTimer = nil }
    }

    // MARK: 模型榜（Leaderboard）

    /// 启动时读缓存：离线首启也有上一份好数据。
    func loadLeaderboardCache() {
        if let cached = ModelLeaderboardCache().load() {
            leaderboardSnapshot = cached
        }
    }

    func beginLeaderboardRefresh() {
        isRefreshingLeaderboard = true
        leaderboardError = nil
    }

    /// 抓取成功：引擎排序 → 发布 → 落缓存。空数组视为失败。
    /// supplement 为 nil 时引擎回退静态能力表（降级不中断）。
    func applyLeaderboard(_ models: [OpenRouterModel], supplement: LeaderboardSupplement?, now: Date = .now) {
        guard !models.isEmpty else {
            markLeaderboardUnavailable()
            return
        }
        let snapshot = ModelLeaderboardEngine.rank(models: models, supplement: supplement, now: now)
        leaderboardSnapshot = snapshot
        isRefreshingLeaderboard = false
        leaderboardError = nil
        ModelLeaderboardCache().save(snapshot)
    }

    /// 抓取失败：保留旧快照，仅提示；从无数据时显示可重试的错误。
    func markLeaderboardUnavailable() {
        isRefreshingLeaderboard = false
        leaderboardError = leaderboardSnapshot == nil ? "榜单暂不可用，请稍后重试" : "网络波动，显示上次数据"
    }

    // MARK: 资讯（News）

    func loadNewsCache() {
        if let cached = NewsCache().load() {
            newsSnapshot = cached
        }
    }

    func beginNewsRefresh() {
        isRefreshingNews = true
        newsError = nil
    }

    func applyNews(_ snapshot: NewsSnapshot) {
        guard !snapshot.items.isEmpty else {
            markNewsUnavailable()
            return
        }
        newsSnapshot = snapshot
        isRefreshingNews = false
        newsError = nil
        NewsCache().save(snapshot)
    }

    func markNewsUnavailable() {
        isRefreshingNews = false
        newsError = newsSnapshot == nil ? "资讯暂不可用，请稍后重试" : "网络波动，显示上次资讯"
    }

    var currentPageIsRefreshing: Bool {
        switch mode {
        case .radar: isRefreshingRadar
        case .leaderboard: isRefreshingLeaderboard
        case .news: isRefreshingNews
        case .projects: isRefreshingProjects || isRefreshingBalances
        case .balance, .compact: isRefreshingBalances || isRefreshing
        case .quota: selectedAccountID == BalanceReading.codexID ? isRefreshing : refreshingBalanceIDs.contains(selectedAccountID)
        case .pricing: false
        }
    }
    var currentPageLastUpdated: Date? {
        switch mode {
        case .radar: radarSnapshot?.checkedAt
        case .leaderboard: leaderboardSnapshot?.checkedAt
        case .news: newsSnapshot?.checkedAt
        case .projects: lastProjectUpdate
        case .quota: allBalanceReadings.first { $0.id == selectedAccountID }?.updatedAt
        case .balance, .compact: allBalanceReadings.compactMap(\.updatedAt).min()
        case .pricing: pricingSnapshot.checkedAt
        }
    }
    var currentPageError: String? {
        switch mode {
        case .radar: return radarSnapshot?.errors.first
        case .leaderboard: return leaderboardError
        case .news: return newsError
        case .projects: return projectRefreshError
        case .quota: return allBalanceReadings.first { $0.id == selectedAccountID }?.stateMessage
        case .balance, .compact:
            let count = allBalanceReadings.filter { if case .stale = $0.state { return true }; if case .failed = $0.state { return true }; return false }.count
            return count == 0 ? nil : "\(count) 个来源需要处理，详情见对应账户"
        case .pricing: return nil
        }
    }
    var refreshRequest: EnergyRefreshRequest { EnergyRefreshRequest.forPage(mode, accountID: selectedAccountID) }

    func beginBalanceRefresh(providers: Set<BalanceProvider>? = nil) {
        refreshingBalanceIDs.formUnion((providers ?? Set(BalanceProvider.allCases)).map(\.id))
        isRefreshingBalances = !refreshingBalanceIDs.isEmpty
    }
    func setRefreshingBalances(_ ids: Set<String>) {
        refreshingBalanceIDs = ids
        isRefreshingBalances = !ids.isEmpty
    }

    func applyBalance(_ reading: BalanceReading) {
        var reading = reading
        reading.resetStatusText = grokResetTracker.observe(reading, now: startsTimers ? .now : clockNow)
        if let index = balances.firstIndex(where: { $0.id == reading.id }) {
            balances[index] = reading.retainingLastSuccess(balances[index])
        } else {
            balances.append(reading)
        }
        balances.sort { lhs, rhs in
            let left = BalanceProvider(rawValue: lhs.id).flatMap { BalanceProvider.allCases.firstIndex(of: $0) } ?? Int.max
            let right = BalanceProvider(rawValue: rhs.id).flatMap { BalanceProvider.allCases.firstIndex(of: $0) } ?? Int.max
            return left < right
        }
        hasLoadedBalances = true
        updateHiddenBalances()
        recordDailyUsage(reading)
    }

    /// 用本机相邻两次读数累计今日用量；跨天清零。服务端没有自然日用量，
    /// 这里只做"本机可见的今日消耗"，并在页面上说明口径。
    private func recordDailyUsage(_ reading: BalanceReading) {
        let now = startsTimers ? Date.now : clockNow
        dailyUsageLedger.record(reading, now: now)
        DailyUsageStore.save(dailyUsageLedger, defaults: defaults)
        publishTodayUsage()
    }
    private func rollDailyUsageIfNeeded(now: Date) {
        let previous = dailyUsageLedger
        dailyUsageLedger.roll(to: now)
        if dailyUsageLedger != previous { DailyUsageStore.save(dailyUsageLedger, defaults: defaults) }
    }
    private func publishTodayUsage() {
        let visibleIDs = Set(allBalanceReadings.filter {
            $0.isFresh(at: clockNow) && $0.sourceIdentity != nil && $0.sourceIdentity == dailyUsageLedger.identities[$0.id]
        }.map(\.id))
        let snapshot = TodayUsageSnapshot(
            codexTokens: hasLoadedProjects ? projectSummary.allProjectTotals.totalTokens : nil,
            moneySpent: dailyUsageLedger.moneySpent.filter { visibleIDs.contains($0.key) },
            pointsSpent: dailyUsageLedger.pointsSpent.filter { visibleIDs.contains($0.key) },
            currencyPrefixes: dailyUsageLedger.currencies.mapValues { $0 == "CNY" ? "¥" : $0 + " " },
            coverageStart: dailyUsageLedger.coverageStart
        )
        if todayUsage != snapshot { todayUsage = snapshot }
    }
    /// Time changes invalidate stale data and daily totals even when every source fails.
    func tick(now: Date) {
        let crossedDay = DailyUsageStore.dayKey(clockNow) != DailyUsageStore.dayKey(now)
        clockNow = now
        if isNightWatchActive { nightWatch.checkBattery(now: now) }
        updateNightWatchNotice()
        pricingSnapshot = PricingEngine.snapshot(at: now, catalog: .builtIn)
        rollDailyUsageIfNeeded(now: now)
        if crossedDay {
            projects = []
            hasLoadedProjects = false
            lastProjectUpdate = nil
        }
        publishTodayUsage()
        updateCountdownVisibility(now: now)
    }

    /// Called by `ClientRunningMonitor` on the main queue whenever 豆包、
    /// WorkBuddy、千问办公、Qoder CN or Trae CN is opened/quit.
    func applyRunningClients(_ ids: Set<String>) {
        guard runningClientIDs != ids else { return }
        for id in runningClientIDs.subtracting(ids) { dailyUsageLedger.breakContinuity(for: id) }
        runningClientIDs = ids
        updateHiddenBalances()
    }

    func setShowsPricingRow(_ enabled: Bool) {
        guard showsPricingRow != enabled else { return }
        showsPricingRow = enabled
        defaults.set(enabled, forKey: Self.pricingRowDefaultsKey)
    }

    func setAutoHideInactiveAccounts(_ enabled: Bool) {
        guard autoHideInactiveAccounts != enabled else { return }
        autoHideInactiveAccounts = enabled
        defaults.set(enabled, forKey: AccountVisibility.autoHideDefaultsKey)
        updateHiddenBalances()
    }

    /// Mini 条的防误触入口：第一次只进入确认态，3 秒内再点才切换。
    /// 菜单等主动入口仍走 `toggleNightWatch()`，不需要确认。
    func requestNightWatchToggle() {
        guard !isNightWatchConfirming else {
            cancelNightWatchConfirmation()
            nightWatch.toggle()
            return
        }
        isNightWatchConfirming = true
        nightWatchConfirmRemaining = 3
        nightWatchConfirmTask?.cancel()
        nightWatchConfirmTask = Task { @MainActor [weak self] in
            for remaining in stride(from: 2, through: 1, by: -1) {
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                guard !Task.isCancelled else { return }
                self?.nightWatchConfirmRemaining = remaining
            }
            try? await Task.sleep(nanoseconds: 1_000_000_000)
            guard !Task.isCancelled else { return }
            self?.isNightWatchConfirming = false
            self?.nightWatchConfirmRemaining = 0
            self?.nightWatchConfirmTask = nil
        }
    }

    func toggleNightWatch() {
        cancelNightWatchConfirmation()
        nightWatch.toggle()
    }

    func stopNightWatch() {
        cancelNightWatchConfirmation()
        nightWatch.stop()
    }

    func shutdownNightWatch(completion: (() -> Void)? = nil) {
        cancelNightWatchConfirmation()
        nightWatch.shutdown(completion: completion)
    }

    private func cancelNightWatchConfirmation() {
        nightWatchConfirmTask?.cancel()
        nightWatchConfirmTask = nil
        isNightWatchConfirming = false
        nightWatchConfirmRemaining = 0
    }

    var nightWatchElapsedText: String? {
        guard let startedAt = nightWatchStartedAt else { return nil }
        let minutes = max(0, Int(clockNow.timeIntervalSince(startedAt)) / 60)
        guard minutes > 0 else { return "已待命" }
        guard minutes >= 60 else { return "已待命 \(minutes) 分钟" }
        let hours = minutes / 60
        let remaining = minutes % 60
        return remaining == 0 ? "已待命 \(hours) 小时" : "已待命 \(hours) 小时 \(remaining) 分"
    }

    func setNightWatchMode(_ mode: NightWatchMode) {
        cancelNightWatchConfirmation()
        nightWatch.setMode(mode)
        if nightWatch.mode == mode { defaults.set(mode.rawValue, forKey: Self.nightWatchModeKey) }
        syncNightWatch()
    }
    var nightWatchDisplayStatuses: [DisplayDimmingStatus] { nightWatch.displayStatuses }
    var nightWatchDisplaySleepFailed: Bool { nightWatch.displaySleepFailed }
    var nightWatchDisplaySleepTimedOut: Bool { nightWatch.displaySleepTimedOut }
    var nightWatchDisplaySleepPending: Bool { nightWatch.isRequestingDisplaySleep }
    var pendingBrightnessRecovery: Bool { nightWatch.pendingBrightnessRecovery }
    var recoveryShortcutAvailable: Bool { nightWatch.recoveryShortcutAvailable }
    func recoverDisplayBrightness() { cancelNightWatchConfirmation(); nightWatch.recoverDisplayBrightness() }

    var nightWatchAutoStoppedAt: Date? { nightWatch.autoStoppedAt }
    var nightWatchAutoStopPercent: Int? { nightWatch.autoStopPercent }

    private func syncNightWatch() {
        if nightWatchMode != nightWatch.mode {
            nightWatchMode = nightWatch.mode
            // Async failure may roll back a mode after setNightWatchMode returned.
            defaults.set(nightWatch.mode.rawValue, forKey: Self.nightWatchModeKey)
        }
        if isNightWatchActive != nightWatch.isActive { isNightWatchActive = nightWatch.isActive }
        if nightWatchStartedAt != nightWatch.startedAt { nightWatchStartedAt = nightWatch.startedAt }
        if lastNightWatchAutoStop != nightWatch.autoStoppedAt {
            lastNightWatchAutoStop = nightWatch.autoStoppedAt
            nightWatchNoticeUntil = nightWatch.autoStoppedAt?.addingTimeInterval(10 * 60)
        }
        updateNightWatchNotice()
    }

    private func updateNightWatchNotice() {
        let notice: String?
        if !isNightWatchActive, let until = nightWatchNoticeUntil, until > clockNow,
           let percent = nightWatch.autoStopPercent {
            notice = "电量 \(percent)%，已自动关闭"
        } else if nightWatch.displaySleepFailed {
            notice = nightWatch.displaySleepTimedOut ? "熄屏超时 · 已保留原待命方式" : "熄屏失败 · 已保留原待命方式"
        } else if nightWatch.isRequestingDisplaySleep {
            notice = "正在请求显示器休眠…"
        } else if isNightWatchActive, nightWatch.mode == .visible {
            notice = nightWatch.pendingBrightnessRecovery ? "可视待命 · 亮度待恢复" : "可视待命"
        } else if isNightWatchActive, nightWatch.mode == .dark {
            notice = "已请求显示器休眠"
        } else if nightWatch.pendingBrightnessRecovery {
            notice = "亮度待恢复 · 更多菜单可恢复"
        } else {
            notice = nil
        }
        if nightWatchNoticeText != notice { nightWatchNoticeText = notice }
    }

    // MARK: 专注倒计时（Focus）

    /// Mini 条整行点击：未开始 → 开始，专注中 → 暂停，暂停中 → 继续，休息中 → 跳过。
    func toggleFocus() {
        cancelNightWatchConfirmation()
        workSession.toggle()
        syncFocus()
    }

    func startFocus() {
        cancelNightWatchConfirmation()
        workSession.start()
        syncFocus()
    }

    func pauseFocus() {
        workSession.pause()
        syncFocus()
    }

    func resumeFocus() {
        workSession.resume()
        syncFocus()
    }

    func skipFocusBreak() {
        workSession.skipBreak()
        syncFocus()
    }

    func postponeFocusBreak() {
        workSession.postponeBreak()
        syncFocus()
    }

    func resetFocus() {
        workSession.reset()
        syncFocus()
    }

    /// 改时长只影响下一轮：正在跑的一轮保持原长度，避免被截断。
    func setFocusWorkMinutes(_ minutes: Int) {
        workSession.updateSettings(WorkSessionSettings(workMinutes: minutes, breakMinutes: focusSettings.breakMinutes))
        syncFocus()
    }

    func setFocusBreakMinutes(_ minutes: Int) {
        workSession.updateSettings(WorkSessionSettings(workMinutes: focusSettings.workMinutes, breakMinutes: minutes))
        syncFocus()
    }

    func setShowsFocusRow(_ enabled: Bool) {
        guard showsFocusRow != enabled else { return }
        showsFocusRow = enabled
        defaults.set(enabled, forKey: WorkSessionPersistence.rowVisibleKey)
    }

    var focusRemainingText: String { workSession.remainingText }

    private func syncFocus() {
        if focusState != workSession.state { focusState = workSession.state }
        if focusSettings != workSession.settings { focusSettings = workSession.settings }
    }

    /// 退出应用：停掉心跳、收起休息卡片，倒计时状态已持久化。
    func shutdownFocus() { workSession.shutdown() }

    private func updateHiddenBalances() {
        let hidden = AccountVisibility.hiddenIDs(
            readings: allBalanceReadings,
            runningClients: runningClientIDs,
            autoHide: autoHideInactiveAccounts
        )
        if hidden != hiddenBalanceIDs { hiddenBalanceIDs = hidden }
    }

    func finishBalanceRefresh() {
        refreshingBalanceIDs = []
        isRefreshingBalances = false
        hasLoadedBalances = true
        lastBalanceUpdate = balances.compactMap(\.updatedAt).min()
        let failures = balances.filter { if case .failed = $0.state { return true }; return false }
        balanceRefreshError = failures.isEmpty ? nil : "\(failures.count) 个账户读取失败，其余账户不受影响"
    }

    func apply(_ result: RateLimitReadResult) {
        let readings = EnergyLogic.accountReadings(from: result)
        let limits = EnergyLogic.quotaLimits(from: result)
        if quotas != readings { quotas = readings }
        if quotaLimits != limits { quotaLimits = limits }
        if resetCredits != result.rateLimitResetCredits { resetCredits = result.rateLimitResetCredits }
        lastQuotaUpdate = startsTimers ? .now : clockNow
        lastQuotaAttempt = lastQuotaUpdate
        isRefreshing = false
        quotaRefreshError = limits.isEmpty ? "账户暂未返回可用额度" : nil
    }

    func markUnavailable() {
        lastQuotaAttempt = startsTimers ? .now : clockNow
        isRefreshing = false
        quotaRefreshError = lastQuotaUpdate == nil
            ? "无法读取额度，请检查 Codex 登录状态后重试"
            : "同步失败，显示上次读数"
    }

    func beginRefresh() { isRefreshing = true; lastQuotaAttempt = startsTimers ? .now : clockNow }
    func beginProjectRefresh() { isRefreshingProjects = true; projectRefreshError = nil }
    func markProjectsUnavailable() {
        isRefreshingProjects = false
        projectRefreshError = "无法读取部分本地日志，请检查目录访问权限后重试"
    }

    func applyProjects(_ summary: ProjectUsageDaySummary) {
        if !hasLoadedProjects { hasLoadedProjects = true }
        if projects != summary.projects { projects = summary.projects }
        lastProjectUpdate = startsTimers ? .now : clockNow
        isRefreshingProjects = false
        projectRefreshError = nil
        publishTodayUsage()
    }

    func setMode(_ mode: EnergyPanelMode) {
        if EnergyPanelMode.intelModes.contains(mode) {
            if lastIntelMode != mode { lastIntelMode = mode }
            defaults.set(mode.rawValue, forKey: Self.lastIntelModeDefaultsKey)
        }
        if self.mode != mode { self.mode = mode }
    }

    /// 一级页签切换；「情报」恢复上次停留的子页（雷达 / 榜单 / 资讯）。
    func selectDashboardTab(_ tab: DashboardTab) {
        setMode(tab == .intel ? lastIntelMode : tab.defaultMode)
    }
    func setCompactMode() { setMode(.compact) }

    /// Switch the 账户 page to another account; remembered across launches so
    /// reopening the page keeps the account the user last looked at.
    func selectAccount(_ id: String) {
        guard ([BalanceReading.codexID] + BalanceProvider.allCases.map(\.id)).contains(id), selectedAccountID != id else { return }
        selectedAccountID = id
        noteAccountOpened(id)
        defaults.set(id, forKey: EnergyStore.selectedAccountDefaultsKey)
    }

    private static let selectedAccountDefaultsKey = "energy-selected-account"

    /// 账户网格排序：使用频率记录与手动置顶（见 AccountRanking.swift）。
    private let usageTracker = AccountUsageTracker()
    private let pinStore = AccountPinStore()

    func isPinned(_ id: String) -> Bool { pinStore.isPinned(id) }

    /// 切换账户置顶；只影响 Mini 条网格顺序。
    func togglePin(_ id: String) { pinStore.toggle(id) }

    /// 清空排序学习数据（频率记录 + 置顶），恢复静态权重排序。
    func resetRankingData() {
        usageTracker.reset()
        pinStore.reset()
    }

    /// 打开账户页时记录一次使用，驱动显性排名。
    private func noteAccountOpened(_ id: String) { usageTracker.recordOpen(id: id) }

    var codexBalanceReading: BalanceReading {
        var reading = BalanceReading.codex(limits: quotaLimits, now: lastQuotaUpdate ?? clockNow)
        reading.updatedAt = lastQuotaUpdate
        reading.lastAttemptAt = lastQuotaAttempt
        if let error = quotaRefreshError { reading.state = reading.hasReading ? .stale(error) : .failed(error) }
        return reading.evaluated(at: clockNow)
    }

    var allBalanceReadings: [BalanceReading] {
        [codexBalanceReading] + balances.filter { $0.id != BalanceReading.codexID }.map { $0.evaluated(at: clockNow) }
    }

    /// What the compact bar shows: the full account list minus accounts whose
    /// client app is closed (or that are not configured), reordered by the
    /// dual ranking engine (usage frequency + capability, pins first).
    var compactBalanceReadings: [BalanceReading] {
        let visible = allBalanceReadings.filter { !hiddenBalanceIDs.contains($0.id) }
        let order = AccountRankingEngine(tracker: usageTracker, pinnedIDs: pinStore.orderedIDs)
            .orderedIDs(visible.map(\.id), now: clockNow)
        var ranked: [BalanceReading] = []
        ranked.reserveCapacity(visible.count)
        for id in order {
            if let reading = visible.first(where: { $0.id == id }) { ranked.append(reading) }
        }
        return ranked
    }

    /// The balance page keeps every account; the Mini bar recommendation is
    /// computed from what is actually visible there so it never recommends an
    /// account the user cannot see on the bar.
    var compactAdvice: UsageAdvice {
        AIUsageAdvisor.advise(readings: compactBalanceReadings, now: clockNow)
    }

    var balanceAdvice: UsageAdvice {
        AIUsageAdvisor.advise(readings: allBalanceReadings, now: clockNow)
    }

    init(defaults: UserDefaults = .standard, now: Date = .now, startsTimers: Bool = true,
         nightWatch: NightWatchController? = nil,
         workSession: WorkSessionController? = nil) {
        self.defaults = defaults
        self.grokResetTracker = GrokResetTracker(defaults: defaults)
        self.startsTimers = startsTimers
        self.nightWatch = nightWatch ?? NightWatchController()
        // 自检 / 快照只构造状态，不发声、不弹休息卡片。
        self.workSession = workSession ?? WorkSessionController(
            defaults: defaults, now: now,
            playsSound: startsTimers, showsBreakCard: startsTimers
        )
        self.showsFocusRow = defaults.object(forKey: WorkSessionPersistence.rowVisibleKey) as? Bool ?? true
        self.clockNow = now
        self.dailyUsageLedger = DailyUsageStore.load(defaults: defaults)
        let selected = defaults.string(forKey: Self.selectedAccountDefaultsKey) ?? BalanceReading.codexID
        self.selectedAccountID = ([BalanceReading.codexID] + BalanceProvider.allCases.map(\.id)).contains(selected) ? selected : BalanceReading.codexID
        self.autoHideInactiveAccounts = defaults.object(forKey: AccountVisibility.autoHideDefaultsKey) as? Bool ?? true
        self.showsPricingRow = defaults.object(forKey: Self.pricingRowDefaultsKey) as? Bool ?? true
        self.pricingSnapshot = PricingEngine.snapshot(at: now, catalog: .builtIn)
        let storedIntel = defaults.string(forKey: Self.lastIntelModeDefaultsKey)
            .flatMap(EnergyPanelMode.init(rawValue:))
        self.lastIntelMode = storedIntel.flatMap { EnergyPanelMode.intelModes.contains($0) ? $0 : nil } ?? .radar
        if let selected = defaults.string(forKey: Self.nightWatchModeKey).flatMap(NightWatchMode.init(rawValue:)) {
            self.nightWatch.setMode(selected)
        }
        self.nightWatch.onChange = { [weak self] in self?.syncNightWatch() }
        syncNightWatch()
        self.workSession.onChange = { [weak self] in self?.syncFocus() }
        syncFocus()
        loadLeaderboardCache()
        loadNewsCache()
        updateHiddenBalances()
        rollDailyUsageIfNeeded(now: now)
        publishTodayUsage()
        if startsTimers {
            clockTimer = Timer.publish(every: 15, on: .main, in: .common).autoconnect()
                .sink { [weak self] date in self?.tick(now: date) }
        }
    }

    func activate(_ target: CompactActionTarget) {
        switch target {
        case .account(let id): cancelNightWatchConfirmation(); selectAccount(id); setMode(.quota)
        case .page(let mode): cancelNightWatchConfirmation(); setMode(mode)
        case .nightWatch: requestNightWatchToggle()
        case .focus: toggleFocus()
        }
    }

    var projectSummary: ProjectUsageDaySummary {
        ProjectUsageDaySummary(projects: projects, sessionSwitchCount: 0)
    }
}
