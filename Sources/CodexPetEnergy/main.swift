import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let store = EnergyStore()
    private let rateLimitClient = CodexRateLimitClient()
    private let projectUsageMonitor = ProjectUsageMonitor()
    private let radarClient = ResetRadarClient()
    private let leaderboardClient = ModelLeaderboardClient()
    private let newsClient = NewsClient()
    private let balanceMonitor = BalanceMonitor()
    private let videoMonitor = VideoComputeMonitor()
    private let clientMonitor = ClientRunningMonitor()
    private var panelController: EnergyPanelController?
    private let controlServer = LocalControlServer()
    private var hasClientSnapshot = false
    private var isWaitingForNightWatchTermination = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        store.resumeSleepOnUpdate(ProcessInfo.processInfo.environment["COMPUTE_RING_UPDATE_SLEEP"])

        // Publish the client-state snapshot before the panel first renders, so a
        // closed 豆包/WorkBuddy/千问办公/Qoder CN/Trae CN never flashes in the
        // compact bar.
        clientMonitor.onChange = { [weak self] accounts in
            guard let self else { return }
            let previous = self.store.runningClientIDs
            self.store.applyRunningClients(accounts)
            // Opening a client should refresh its figures now instead of waiting
            // for the five-minute balance tick. The launch snapshot is skipped
            // because the initial refresh is already scheduled.
            let opened = accounts.subtracting(previous)
            if self.hasClientSnapshot, !opened.isEmpty {
                self.balanceMonitor.refresh(providers: Set(opened.compactMap(BalanceProvider.init(rawValue:))))
            }
            // 千问办公's local MCP socket becomes available several seconds
            // after the launch notification (the client's adaptor starts after
            // app-ready). The first fetch retries for 12 s; this one delayed
            // safety net covers a very slow cold start without polling forever.
            if self.hasClientSnapshot, opened.contains(BalanceProvider.qwenwork.id) {
                DispatchQueue.main.asyncAfter(deadline: .now() + 20) { [weak self] in
                    self?.balanceMonitor.refresh(providers: [.qwenwork])
                }
            }
            self.hasClientSnapshot = true
        }
        clientMonitor.start()

        panelController = EnergyPanelController(
            store: store,
            retestVideo: { [weak self] in self?.videoMonitor.refresh() },
            refreshBalances: { [weak self] in
                guard let self else { return }
                self.store.beginBalanceRefresh()
                self.balanceMonitor.refresh()
            },
            refreshData: { [weak self] in
                guard let self else { return }
                let request = self.store.refreshRequest
                if request.radar { self.store.requestRadarRefresh(); return }
                if request.leaderboard { self.leaderboardClient.refresh() }
                if request.news { self.newsClient.refresh() }
                if request.projects {
                    self.store.beginProjectRefresh()
                    self.projectUsageMonitor.refresh(force: true)
                }
                if request.codex {
                    self.store.beginRefresh()
                    self.rateLimitClient.refresh()
                }
                if !request.balances.isEmpty { self.balanceMonitor.refresh(providers: request.balances) }
                if request.system { self.store.refreshSystemMetrics() }
                // 顶部刷新顺带刷新视频算力；单飞保证不会并发打接口。
                // 系统页的刷新只读本机计数，不顺带打网络。
                if !request.isSystemOnly { self.videoMonitor.refresh() }
            }
        )

        panelController?.startUpdateChecks()
        store.requestRadarRefresh = { [weak self] in
            guard let self, !self.store.isRefreshingRadar, self.store.radarRefreshQueuedUntil == nil else { return }
            self.radarClient.refreshManually()
            if !self.store.isRefreshing {
                self.store.beginRefresh()
                self.rateLimitClient.refresh()
            }
            if self.store.showsAntigravityRadar {
                self.balanceMonitor.refresh(providers: [.antigravity])
            }
        }
        radarClient.onQueued = { [weak self] date in self?.store.radarRefreshQueuedUntil = date }
        radarClient.onLoading = { [weak self] in self?.store.beginRadarRefresh() }
        radarClient.onUpdate = { [weak self] in self?.store.applyRadar($0) }
        radarClient.start()
        if CommandLine.arguments.contains("--test-reset-channels") {
            store.resetAlarm.testChannels()
        }
        leaderboardClient.onLoading = { [weak self] in self?.store.beginLeaderboardRefresh() }
        leaderboardClient.onModels = { [weak self] models, supplement in self?.store.applyLeaderboard(models, supplement: supplement) }
        leaderboardClient.onError = { [weak self] _ in self?.store.markLeaderboardUnavailable() }
        leaderboardClient.start()
        newsClient.onLoading = { [weak self] in self?.store.beginNewsRefresh() }
        newsClient.onUpdate = { [weak self] in self?.store.applyNews($0) }
        newsClient.onError = { [weak self] _ in self?.store.markNewsUnavailable() }
        newsClient.start()
        rateLimitClient.onSnapshot = { [weak self] result in
            self?.store.apply(result)
        }
        rateLimitClient.onUnavailable = { [weak self] in
            self?.store.markUnavailable()
        }
        projectUsageMonitor.onUpdate = { [weak self] summary in
            self?.store.applyProjects(summary)
        }
        projectUsageMonitor.onFailure = { [weak self] in self?.store.markProjectsUnavailable() }
        balanceMonitor.onRefreshing = { [weak self] ids in self?.store.setRefreshingBalances(ids) }
        balanceMonitor.onReading = { [weak self] reading in self?.store.applyBalance(reading) }
        balanceMonitor.onFinished = { [weak self] in self?.store.finishBalanceRefresh() }
        store.retryVideoPlatform = { [weak self] kind in self?.videoMonitor.refresh(platform: kind) }
        videoMonitor.onSnapshot = { [weak self] snapshot, refreshing in
            self?.store.applyVideoCompute(snapshot, refreshing: refreshing)
        }
        store.beginRefresh()
        store.beginProjectRefresh()
        store.beginBalanceRefresh()
        store.beginVideoComputeRefresh()
        rateLimitClient.start()
        projectUsageMonitor.start()
        balanceMonitor.start()
        videoMonitor.start()
        do {
            try controlServer.start { [weak self] request in
                self?.panelController?.control(request) ?? ["ok": false, "error": "窗口未就绪"]
            }
        } catch { NSLog("本地 CLI 启动失败：%@", String(describing: error)) }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        panelController?.revealPanel()
        return false
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard !isWaitingForNightWatchTermination else { return .terminateLater }
        isWaitingForNightWatchTermination = true
        // Keep the event loop alive until even a launch-in-progress has cancelled
        // and reaped its child; never wait synchronously on the main thread.
        store.shutdownNightWatch { [weak self] in
            DispatchQueue.main.async {
                self?.isWaitingForNightWatchTermination = false
                sender.reply(toApplicationShouldTerminate: true)
            }
        }
        return .terminateLater
    }

    func applicationWillTerminate(_ notification: Notification) {
        store.shutdownNightWatch()
        store.shutdownFocus()
        store.shutdownSystemMonitoring()
        radarClient.stop()
        leaderboardClient.stop()
        newsClient.stop()
        balanceMonitor.stop()
        videoMonitor.stop()
        clientMonitor.stop()
        controlServer.stop()
        rateLimitClient.stop()
        projectUsageMonitor.stop()
        store.flushUsageHistory()
    }
}

let launchArguments = Array(CommandLine.arguments.dropFirst())
if launchArguments == ["--dispatch-reset-notice"] {
    guard UserDefaults.standard.bool(forKey: "radar.strong.enabled"),
          UserDefaults.standard.bool(forKey: "radar.strong.mail"),
          let route = ResetMailRoute.load(),
          let parts = try? JSONDecoder().decode([String].self, from: FileHandle.standardInput.readDataToEndOfFile()),
          parts.count == 2, parts[0].count < 80, !parts[0].contains(where: { $0.isNewline }),
          parts[1].count < 500, parts[0].hasPrefix("Codex ") || parts[0] == "算力环 · 通道测试" else { exit(1) }
    print(route.submit(subject: parts[0], body: parts[1]))
    exit(0)
} else if launchArguments.first == "--cli" {
    exit(EnergyCLI.run(Array(launchArguments.dropFirst())))
} else if launchArguments.contains("--api-serve") {
    // 本地只读 HTTP API 子进程：不建窗口、不启动 AppKit，只转发只读命令。
    exit(LocalAPIRunner.serve())
} else if launchArguments.contains("--mcp") {
    // MCP stdio：stdout 只写 JSON-RPC，日志走 stderr。
    exit(MCPServer.run())
} else if let index = launchArguments.firstIndex(of: "--right-click-self-test") {
    // 隐藏入口：进程内合成事件验证右键 / Control+左键的菜单路由，只在独立测试实例里跑。
    // 不移动光标、不注入系统事件、不弹真实菜单，也不读写用户偏好。
    MainActor.assumeIsolated {
        exit(RightClickSelfTest.run(arguments: Array(launchArguments.dropFirst(index + 1))) ? EXIT_SUCCESS : EXIT_FAILURE)
    }
} else if launchArguments == ["--reset-cards"] {
    MainActor.assumeIsolated {
        let application = NSApplication.shared
        application.setActivationPolicy(.accessory)
        let delegate = ResetCardsWindow()
        application.delegate = delegate
        withExtendedLifetime(delegate) { application.run() }
    }
} else if launchArguments.contains("--self-test") {
    MainActor.assumeIsolated {
        exit(SelfTest.run() ? EXIT_SUCCESS : EXIT_FAILURE)
    }
} else {
    MainActor.assumeIsolated {
        let application = NSApplication.shared
        let delegate = AppDelegate()
        application.delegate = delegate
        withExtendedLifetime(delegate) {
            application.run()
        }
    }
}
