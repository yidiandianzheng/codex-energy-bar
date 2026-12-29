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
    /// Mini 的形态：横条或贴边竖条。语义仍是 compact，不是新的页面模式。
    @Published private(set) var panelForm: CompactPanelForm
    @Published private(set) var railCondensed = false
    var railIdleDelay: RailIdleDelay { RailIdleDelay.load(from: defaults) }
    var canAutoCondenseRail: Bool {
        startsTimers && mode == .compact && panelForm == .rail && railIdleDelay != .never
    }
    func setRailDelay(_ delay: RailIdleDelay) {
        defaults.set(delay.rawValue, forKey: RailIdleDelay.key)
        setRailCondensed(false)
    }
    func setRailCondensed(_ condensed: Bool) {
        let next = condensed && mode == .compact && panelForm == .rail && railIdleDelay != .never
        if railCondensed != next { railCondensed = next }
    }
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

    /// 视频算力：独立于编程账户的只读快照（LibTV 积分 / 官方试算分钟数、小云雀官方积分 / 价目、
    /// 新片场 AIGC 的 Shotlab 创作币余额）。
    /// 不进入 BalanceProvider.allCases、balanceAdvice 或 Mini 紧凑栏。
    @Published private(set) var videoCompute = VideoComputeSnapshot.loading
    @Published private(set) var refreshingVideoPlatforms: Set<VideoPlatformKind> = []
    var isRefreshingVideoCompute: Bool { !refreshingVideoPlatforms.isEmpty }
    var retryVideoPlatform: (VideoPlatformKind) -> Void = { _ in }

    func beginVideoComputeRefresh() { refreshingVideoPlatforms = Set(VideoPlatformKind.allCases) }

    func applyVideoCompute(_ snapshot: VideoComputeSnapshot, refreshing: Set<VideoPlatformKind> = []) {
        var annotated = snapshot
        if startsTimers, let ratios = try? VideoCreditConversionStore.load() {
            for i in annotated.platforms.indices {
                annotated.platforms[i].personalConversion = ratios[annotated.platforms[i].id]
            }
        }
        videoCompute = annotated
        refreshingVideoPlatforms = refreshing
    }

    /// 侧边条（rail）的视频平台行。只读同一份 `videoCompute` 快照，不另发请求；
    /// 与 `compactBalanceReadings` 完全独立：不受自动隐藏、排序、建议影响，也不进账户菜单。
    /// 窗口高度与内容必须用同一个来源，所以控制器和视图都读这里。
    var railVideoReadings: [VideoPlatformReading] { videoCompute.railReadings }

    /// rail 视频区的行数（不含标题行）；快照为空时是 loading 占位的 2 行。
    var railVideoRows: Int { railVideoReadings.count }

    func railLayout(screenHeight: CGFloat) -> EnergyPanelLayout.RailContent {
        let accounts = compactBalanceReadings
        let codex = accounts.first { $0.id == BalanceReading.codexID }
        let video = railVideoReadings
        var accountResetRows: [String: Int] = [:]
        // Antigravity 的 5 小时 / 每周两个窗口各占一行重置时间；读数不新鲜时不占位。
        if let antigravity = accounts.first(where: { $0.id == BalanceProvider.antigravity.id }),
           case .ok = antigravity.state {
            let rows = antigravity.windows.filter { $0.resetAt != nil }.count
            if rows > 0 { accountResetRows[antigravity.id] = rows }
        }
        let radarNow = startsTimers ? Date() : clockNow
        let agHigh = radarSnapshot?.ag.label(radarNow, alertsOnly: true) != nil
        let reserved = agHigh ? EnergyPanelLayout.railStatusHeight : 0
        var layout = EnergyPanelLayout.railContent(readings: accounts, videoRows: video.count,
            screenHeight: screenHeight - reserved, resetCreditCount: resetCredits?.availableCount ?? 0,
            apiBenefitRegistered: APIBenefitSnapshot.stored(in: defaults) != nil,
            codexDateCount: codex?.windows.count ?? 0,
            videoDateCount: video.reduce(0) { $0 + $1.railDateLines.count },
            accountResetRowCounts: accountResetRows,
            forecastRowCount: EnergyPanelLayout.railForecastMaxRows, includeNightWatch: true)
        layout.size.height += reserved
        if railCondensed {
            layout.shorten(videoRows: video.count,
                           statusRows: (isNightWatchActive || sleepStatus != nil ? 1 : 0) + (focusState.isActive ? 1 : 0),
                           alertRows: (radarSnapshot?.alertRows(now: radarNow).count ?? 0) + (finalRadarCountdown ? 1 : 0))
        }
        return layout
    }

    /// 今日用量（本机差值累计，见 DailyUsage.swift）。
    @Published private(set) var todayUsage = TodayUsageSnapshot.empty
    private var dailyUsageLedger: DailyUsageLedger
    private let defaults: UserDefaults
    private let grokResetTracker: GrokResetTracker
    @Published private(set) var clockNow: Date
    @Published private(set) var refreshingBalanceIDs: Set<String> = []
    private var clockTimer: AnyCancellable?
    private var conversionObserver: AnyCancellable?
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
    /// 自己写入偏好时置 true：`UserDefaults.didChangeNotification` 会把这次写入
    /// 再送回来一次，这个守卫让「我改的」和「外面改的」两条路径不互相打转。
    private var isApplyingAutoHidePreference = false
    /// 磁盘偏好被外部改写（`defaults write`、自动化脚本、另一份 App 副本、用户
    /// 在另一个会话里点菜单）时的同步来源。
    private var autoHideDefaultsObserver: NSObjectProtocol?

    /// AI 24小时待命：保持电脑运行，熄屏模式允许显示器休眠；锁屏由系统决定。
    var showNightWatchModes: (() -> Void)?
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
    private let sleepTimer: SystemSleepTimer
    @Published private(set) var sleepDeadline: Date?
    @Published private(set) var sleepProblem: String?
    var sleepStatus: String? {
        if let sleepProblem { return sleepProblem }
        guard let sleepDeadline else { return nil }
        let time = sleepDeadline.formatted(date: .omitted, time: .shortened)
        return (Calendar.current.isDateInTomorrow(sleepDeadline) ? "明天 " : "") + time + " 休眠"
    }

    func scheduleSleep(minutes: Int) {
        cancelNightWatchConfirmation()
        guard nightWatch.lowBatteryReading == nil else {
            sleepTimer.cancel()
            sleepProblem = "电量过低，请接电后设置休眠"
            return
        }
        sleepTimer.schedule(minutes: minutes)
    }
    /// 只在更新启动的这一刻读取交接值，普通启动不恢复旧定时器。
    func resumeSleepOnUpdate(_ handoff: String?) {
        guard let handoff, sleepDeadline == nil, nightWatch.lowBatteryReading == nil else { return }
        let fields = handoff.split(separator: ",")
        guard fields.count == 2, let issued = Double(fields[0]), let deadline = Double(fields[1]),
              (0...60).contains(Date().timeIntervalSince1970 - issued),
              deadline > issued + 60 else { return }
        sleepTimer.schedule(at: Date(timeIntervalSince1970: deadline))
    }

    func cancelSleep() {
        sleepTimer.cancel()
        sleepProblem = nil
    }

    /// 专注倒计时：工作 45 分钟 → 休息 5 分钟，到点静音提醒。
    @Published private(set) var focusState = WorkSessionState()
    @Published private(set) var focusSettings = WorkSessionSettings.default
    /// Mini 条是否保留专注行。默认显示，可在「更多」关闭。
    @Published private(set) var showsFocusRow: Bool
    private let workSession: WorkSessionController

    @Published var showsAntigravityRadar = false
    @Published private(set) var radarSnapshot: ResetRadarSnapshot?
    @Published private(set) var isRefreshingRadar = false
    @Published var radarRefreshQueuedUntil: Date?
    var requestRadarRefresh: () -> Void = {}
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
    /// 用量趋势与额度预测：读数序列与每日归档都在本机，失败读数不进样本。
    @Published private(set) var insights = UsageInsightsSnapshot.empty
    private let insightsController: UsageInsightsController
    /// 「系统」页：只在页面真的在屏上时按 2 秒节奏采样，离开时保留最后一份快照。
    /// 采样器只读内核计数，不落盘、不联网；自检与快照模式（`startsTimers == false`）绝不启动。
    @Published private(set) var systemSnapshot: SystemMetricsSnapshot?
    @Published private(set) var systemError: String?
    @Published private(set) var isSystemSampling = false
    private let systemSampler = SystemMetricsSampler()
    /// 面板当前是否在屏（隐藏 / 收起时为 false）；与「停在系统页」两个条件都成立才采样。
    private var isSystemPageVisible = true
    lazy var ringAudio = RingAudio(defaults: defaults)
    lazy var resetAlarm = ResetAlarmController(defaults: defaults, audio: ringAudio)
    @Published private(set) var finalRadarCountdown = false
    private var countdownVisibilityTimer: AnyCancellable?
    func beginRadarRefresh() {
        radarRefreshQueuedUntil = nil
        isRefreshingRadar = true
    }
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
        let target = radarSnapshot?.countdownTarget(now: now)
        let visible = target != nil
        let remaining = target?.timeIntervalSince(now) ?? 0
        let final = remaining > 0 && remaining <= 10800
        if finalRadarCountdown != final { finalRadarCountdown = final }
        if startsTimers {
            if let radarSnapshot { resetAlarm.update(radarSnapshot, now: now) }
            ringAudio.tick(target: target, now: now, alarmRinging: resetAlarm.ringing(at: now))
        }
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

    // MARK: 系统指标（System）

    /// 手动刷新与「进入系统页」共用这一个入口：采样器已在跑就什么都不做，
    /// 2 秒节奏自然会给出下一份读数；停着才按当前可见性拉起。
    func refreshSystemMetrics() {
        syncSystemSampling()
    }

    /// 面板在屏 / 收起、应用被隐藏 / 恢复时由控制器调用：这是「页面可见」的另一半条件。
    func setSystemPageVisible(_ visible: Bool) {
        guard isSystemPageVisible != visible else { return }
        isSystemPageVisible = visible
        syncSystemSampling()
    }

    /// 采样器 → 存储。离开系统页后到达的迟到读数直接丢弃，界面继续显示上一份快照。
    func applySystemSnapshot(_ snapshot: SystemMetricsSnapshot) {
        if startsTimers, mode != .system || !isSystemPageVisible { return }
        systemSnapshot = snapshot
        // 只有整页一个数都拿不到才算错误；单项缺值由快照自带的短句说明。
        let nothingReadable = snapshot.cpu.usedPercent == nil && snapshot.memory.usedBytes == nil
            && snapshot.disk.usedBytes == nil && snapshot.network.downBytesPerSecond == nil
            && snapshot.network.upBytesPerSecond == nil && snapshot.processEnergy.totalWatts == nil
        systemError = nothingReadable ? "本机系统读数暂不可用，其余账户与页面不受影响" : nil
    }

    /// 退出应用：停表并清掉基线，不给下一次启动留脏数据。
    func shutdownSystemMonitoring() {
        isSystemSampling = false
        systemSampler.shutdown()
    }

    /// 「停在系统页」与「面板在屏」两个条件同时成立才采样；自检与快照一律不启动。
    private func syncSystemSampling() {
        let shouldSample = startsTimers && mode == .system && isSystemPageVisible
        guard shouldSample != isSystemSampling else { return }
        isSystemSampling = shouldSample
        if shouldSample { systemSampler.start() } else { systemSampler.stop() }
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
        case .trends: false
        // 采样器在页面期间一直在跑，只有等第一份读数时才算「刷新中」。
        case .system: isSystemSampling && systemSnapshot == nil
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
        case .trends: insights.generatedAt == .distantPast ? nil : insights.generatedAt
        case .system: systemSnapshot?.sampledAt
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
        case .pricing, .trends: return nil
        case .system: return systemError
        }
    }
    var refreshRequest: EnergyRefreshRequest { EnergyRefreshRequest.forPage(mode, accountID: selectedAccountID) }

    func beginBalanceRefresh(providers: Set<BalanceProvider>? = nil) {
        refreshingBalanceIDs.formUnion((providers ?? Set(BalanceProvider.allCases)).map(\.id))
        isRefreshingBalances = !refreshingBalanceIDs.isEmpty
    }
    func setRefreshingBalances(_ ids: Set<String>) {
        if refreshingBalanceIDs != ids { refreshingBalanceIDs = ids }
        if isRefreshingBalances != !ids.isEmpty { isRefreshingBalances = !ids.isEmpty }
    }

    func applyBalance(_ reading: BalanceReading) {
        var reading = reading
        reading.resetStatusText = grokResetTracker.observe(reading, now: startsTimers ? .now : clockNow)
        var nextBalances = balances
        if let index = balances.firstIndex(where: { $0.id == reading.id }) {
            nextBalances[index] = reading.retainingLastSuccess(balances[index])
        } else {
            nextBalances.append(reading)
            nextBalances.sort { lhs, rhs in
                let left = BalanceProvider(rawValue: lhs.id).flatMap { BalanceProvider.allCases.firstIndex(of: $0) } ?? Int.max
                let right = BalanceProvider(rawValue: rhs.id).flatMap { BalanceProvider.allCases.firstIndex(of: $0) } ?? Int.max
                return left < right
            }
        }
        if nextBalances != balances { balances = nextBalances }
        if !hasLoadedBalances { hasLoadedBalances = true }
        updateHiddenBalances()
        recordDailyUsage(reading)
        refreshInsights()
    }

    /// 竞品口径：把瞬时读数变成可预测的时间序列，并按本地日归档当日 Token。
    /// 只在余额/项目刷新与 15 秒时钟 tick 时调用；归档写盘内部再按 5 分钟节流。
    private func refreshInsights() {
        let now = startsTimers ? Date() : clockNow
        let totals = hasLoadedProjects ? projectSummary.allProjectTotals : nil
        let next = insightsController.record(readings: allBalanceReadings, projectTotals: totals, now: now)
        if insights != next { insights = next }
    }

    func flushUsageHistory() { insightsController.flushPendingWrites() }

    /// 导出本机归档到 Application Support，返回写出的文件路径。
    /// 导出内容是纯聚合数据：不含凭据、会话正文、项目绝对路径。
    @discardableResult
    func exportInsights(_ format: String) -> String? {
        guard startsTimers else { return nil }
        let isCSV = format == "csv"
        let payload: Data? = isCSV
            ? insightsController.exportCSV().data(using: .utf8)
            : insightsController.exportJSON()
        guard let payload else { return nil }
        let directory = UsageHistoryStore.defaultDirectory()
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
                                                    attributes: [.posixPermissions: 0o700])
            let url = directory.appendingPathComponent(isCSV ? "usage-export.csv" : "usage-export.json")
            try payload.write(to: url, options: .atomic)
            return url.path
        } catch { return nil }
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
        // 15 秒一次的低成本兜底：`UserDefaults.didChangeNotification` 对跨进程写入
        // 并不保证送达（cfprefsd 只保证值会重新读），这里保证内存最终一定追上磁盘。
        syncAutoHideFromDefaults()
        clockNow = now
        if isNightWatchActive { nightWatch.checkBattery(now: now) }
        if sleepDeadline != nil, nightWatch.lowBatteryReading != nil {
            sleepTimer.cancel()
            sleepProblem = "电量过低，已取消定时休眠"
        }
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
        refreshInsights()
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
        guard autoHideInactiveAccounts != enabled else {
            // 内存值已经对了：仍然写一次盘，保证「内存 = 磁盘」在不一致时被修回来。
            if AccountVisibilityPreference.load(defaults: defaults) != enabled {
                isApplyingAutoHidePreference = true
                AccountVisibilityPreference.save(enabled, defaults: defaults)
                isApplyingAutoHidePreference = false
            }
            return
        }
        // 先落盘再改内存：`--cli status` 报的是内存值，磁盘是唯一可信来源，
        // 两边任何一刻分叉都会被下一条读取路径（status / tick / 通知）纠正。
        isApplyingAutoHidePreference = true
        AccountVisibilityPreference.save(enabled, defaults: defaults)
        isApplyingAutoHidePreference = false
        autoHideInactiveAccounts = enabled
        updateHiddenBalances()
    }

    /// 把磁盘上的自动隐藏偏好同步进内存，并重算 Mini 条的隐藏集合。
    ///
    /// 为什么启动读一次不够：这个键可以被外部改写（`defaults write
    /// com.local.codex-pet-energy energy-auto-hide-inactive-accounts 1`、自动化
    /// 脚本、另一份 App 副本、`energyctl` 命令），而 `--cli status` 报告的是**内存**
    /// 值。1.5.19 现场就出现过内存 `false` / 磁盘 `1` 的分叉，于是用户看到的竖条
    /// 和 CLI 报的策略对不上。这里给三条路径共用同一个入口：
    /// ① `UserDefaults.didChangeNotification`（进程内 / 同机改写都会来）；
    /// ② 15 秒时钟 `tick`（通知在跨进程写入时并不保证送达，兜底轮询）；
    /// ③ CLI / HTTP / MCP 只读入口在构造响应前（保证「读到的就是磁盘上的」）。
    ///
    /// - Returns: 是否真的改了内存状态（供自检断言）。
    @discardableResult
    func syncAutoHideFromDefaults() -> Bool {
        guard !isApplyingAutoHidePreference else { return false }
        let persisted = AccountVisibilityPreference.load(defaults: defaults)
        guard autoHideInactiveAccounts != persisted else { return false }
        autoHideInactiveAccounts = persisted
        updateHiddenBalances()
        return true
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
        sleepTimer.shutdown()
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

    var restAnchor: (() -> CGRect?)? {
        get { workSession.restAnchor }
        set { workSession.restAnchor = newValue }
    }
    var usesFishBreak: Bool { workSession.usesFishBreak }
    var danceTitle: String? { workSession.danceTitle }
    var fishBreakVisible: Bool { workSession.fishBreakVisible }
    var fishBreakPreview: Bool { workSession.fishBreakPreview }
    func toggleFishBreak() { workSession.toggleFishBreak() }
    func previewFishBreak() { workSession.previewFishBreak() }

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
        refreshInsights()
    }

    func setMode(_ mode: EnergyPanelMode) {
        if mode == .radar && self.mode != mode {
            let now = Date()
            showsAntigravityRadar = radarSnapshot?.ag.label(now, alertsOnly: true) != nil
                && radarSnapshot?.alert(now: now) == nil
        }
        if EnergyPanelMode.intelModes.contains(mode) {
            if lastIntelMode != mode { lastIntelMode = mode }
            defaults.set(mode.rawValue, forKey: Self.lastIntelModeDefaultsKey)
        }
        if self.mode != mode {
            // 先切到详情，避免超 Mini 抢先触发一次 168 点侧栏展开动画。
            self.mode = mode
            setRailCondensed(false)
        }
        // 进出系统页即启停采样；离开时保留最后一份快照，回来先看到旧读数再被刷新。
        syncSystemSampling()
    }

    /// 一级页签切换；「情报」恢复上次停留的子页（雷达 / 榜单 / 资讯）。
    func selectDashboardTab(_ tab: DashboardTab) {
        setMode(tab == .intel ? lastIntelMode : tab.defaultMode)
    }
    func setCompactMode() { setMode(.compact) }

    /// 切换 Mini 形态；窗口尺寸与位置由控制器随后重算，这里只负责状态与持久化。
    func setPanelForm(_ form: CompactPanelForm) {
        guard panelForm != form else { return }
        setRailCondensed(false)
        panelForm = form
        form.save(defaults: defaults)
    }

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
        AIUsageAdvisor.advise(readings: compactBalanceReadings, now: clockNow, insights: insights)
    }

    var balanceAdvice: UsageAdvice {
        AIUsageAdvisor.advise(readings: allBalanceReadings, now: clockNow, insights: insights)
    }

    init(defaults: UserDefaults = .standard, now: Date = .now, startsTimers: Bool = true,
         nightWatch: NightWatchController? = nil,
         sleepTimer: SystemSleepTimer? = nil,
         workSession: WorkSessionController? = nil) {
        self.defaults = defaults
        self.grokResetTracker = GrokResetTracker(defaults: defaults)
        self.startsTimers = startsTimers
        // 自检 / 快照只构造状态，不写用户数据目录（沿用临时的 UserDefaults suite）。
        self.insightsController = UsageInsightsController(persists: startsTimers)
        self.nightWatch = nightWatch ?? NightWatchController()
        self.sleepTimer = sleepTimer ?? SystemSleepTimer()
        // 自检 / 快照只构造状态，不发声、不弹休息卡片。
        self.workSession = workSession ?? WorkSessionController(
            defaults: defaults, now: now,
            showsBreakCard: startsTimers
        )
        self.showsFocusRow = defaults.object(forKey: WorkSessionPersistence.rowVisibleKey) as? Bool ?? true
        self.panelForm = CompactPanelForm.load(defaults: defaults)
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
        self.sleepTimer.beforeSleep = { [weak self] in self?.stopNightWatch() }
        self.sleepTimer.onChange = { [weak self] in
            guard let self else { return }
            self.sleepDeadline = self.sleepTimer.deadline
            self.sleepProblem = self.sleepTimer.failure
        }
        syncNightWatch()
        if startsTimers {
            self.workSession.breakAudio = ringAudio
        }
        self.workSession.onChange = { [weak self] in self?.syncFocus() }
        syncFocus()
        loadLeaderboardCache()
        loadNewsCache()
        updateHiddenBalances()
        // 启动读一次不够：磁盘上的自动隐藏偏好可以被外部进程改写，
        // 这里订阅 didChange，把每次变化（无论来自哪里）同步进内存。
        autoHideDefaultsObserver = NotificationCenter.default.addObserver(
            forName: UserDefaults.didChangeNotification, object: defaults, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.syncAutoHideFromDefaults() }
        }
        rollDailyUsageIfNeeded(now: now)
        publishTodayUsage()
        // 采样回调来自工具级后台队列，这里统一换回主线程再写 @Published 状态。
        // 放在所有存储属性之后：EnergyStore 构造完才可能接住快照。
        systemSampler.onSnapshot = { [weak self] snapshot in
            Task { @MainActor in self?.applySystemSnapshot(snapshot) }
        }
        if startsTimers {
            conversionObserver = NotificationCenter.default.publisher(for: VideoCreditConversionStore.didSave)
                .sink { [weak self] _ in
                    guard let self else { return }
                    self.applyVideoCompute(self.videoCompute, refreshing: self.refreshingVideoPlatforms)
                }
            clockTimer = Timer.publish(every: 15, on: .main, in: .common).autoconnect()
                .sink { [weak self] date in self?.tick(now: date) }
        }
    }

    func activate(_ target: CompactActionTarget) {
        switch target {
        case .account(let id): cancelNightWatchConfirmation(); selectAccount(id); setMode(.quota)
        case .antigravityRadar:
            cancelNightWatchConfirmation()
            setMode(.radar)
            showsAntigravityRadar = true
        case .page(let mode): cancelNightWatchConfirmation(); setMode(mode)
        case .nightWatch: requestNightWatchToggle()
        case .nightWatchMode:
            cancelNightWatchConfirmation()
            showNightWatchModes?()
        case .focus: toggleFocus()
        }
    }

    deinit {
        // 块式通知观察者必须显式摘掉，否则 store 释放后仍会被回调。
        if let observer = autoHideDefaultsObserver {
            NotificationCenter.default.removeObserver(observer)
        }
    }

    var projectSummary: ProjectUsageDaySummary {
        ProjectUsageDaySummary(projects: projects, sessionSwitchCount: 0)
    }
}
