import AppKit
import SwiftUI

/// Explicit demonstration data. Isolated preferences, no client, network or production ledger.
@main struct DashboardSnapshots {
    @MainActor static func main() throws {
        NSApplication.shared.setActivationPolicy(.prohibited)
        let destination = URL(fileURLWithPath: CommandLine.arguments[1])
        try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true)
        let now = Date()
        let suite = "compute-ring-demo-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        for dark in [false, true] {
            for scenario in CommandLine.arguments.contains("--projects-only") ? ["normal"] : ["normal", "errors", "stale", "long-values"] {
                defaults.removePersistentDomain(forName: suite)
                let store = EnergyStore(defaults: defaults, now: now.addingTimeInterval(-300), startsTimers: false)
                var samples: [BalanceReading] = []
                let quotaResult = RateLimitReadResult(rateLimits: RateLimitSnapshot(limitId: "codex", primary: RateLimitWindow(usedPercent: 32, windowDurationMins: 300, resetsAt: now.addingTimeInterval(7200).timeIntervalSince1970), secondary: RateLimitWindow(usedPercent: 58, windowDurationMins: 10080, resetsAt: now.addingTimeInterval(3 * 86400).timeIntervalSince1970)), rateLimitsByLimitId: nil)
                store.apply(quotaResult)
                for provider in BalanceProvider.allCases {
                    let isCredits = provider == .qwenwork || provider == .qoder || provider == .trae
                    let isPoints = provider == .workbuddy || provider == .workbuddyintl || provider == .dumate
                    var reading = BalanceReading(id: provider.id, title: provider.title, systemImage: provider.systemImage,
                        valueText: provider == .doubao ? "71"
                            : isCredits ? (scenario == "long-values" ? "123,456,789.1" : (provider == .qwenwork ? "1,989.6" : provider == .qoder ? "373.0" : "576.9"))
                            : (scenario == "long-values" ? "123,456,789.12" : "43.06"),
                        unitPrefix: provider == .deepseek ? "¥" : nil,
                        unitSuffix: provider == .doubao ? "%" : (isPoints || isCredits ? " 积分" : nil),
                        caption: provider == .deepseek ? "账户余额" : (isCredits ? "套餐积分剩余" : "剩余可用"),
                        detail: "演示账户 · 仅供界面检查",
                        percent: provider == .doubao ? 71 : (provider == .qoder ? 93 : (provider == .trae ? 96 : nil)),
                        windows: provider == .doubao ? [BalanceWindowReading(id: "demo-window", title: "当前时段", remainingPercent: 71, resetAt: now.addingTimeInterval(3600), isPrimary: true)] : [],
                        state: .ok, sourceURL: nil, updatedAt: now.addingTimeInterval(-300), numericValue: scenario == "long-values" ? 123456791.12 : (provider == .deepseek ? 45.06 : (isCredits ? 1989.59 : 43.06)), numericUsedValue: isPoints ? 100 : (isCredits ? 23.1 : nil), currency: provider == .deepseek ? "CNY" : (isCredits ? "credits" : nil), sourceIdentity: "demo-" + provider.id)
                    if scenario == "errors" {
                        reading = provider.placeholder()
                        reading.state = provider == .deepseek ? .unconfigured("尚未配置演示 API Key") : .failed("演示：客户端未运行，请打开客户端后刷新。其余账户仍可查看。")
                    }
                    if scenario == "stale" { reading.updatedAt = now.addingTimeInterval(-3600); reading.state = .stale("演示：本次读取失败，保留上次读数") }
                    store.applyBalance(reading)
                    samples.append(reading)
                }
                store.tick(now: now)
                store.apply(quotaResult)
                if scenario == "normal" || scenario == "long-values" {
                    for var reading in samples {
                        reading.updatedAt = now
                        if reading.id == "deepseek" { reading.numericValue = scenario == "long-values" ? 123456789.12 : 43.06 }
                        if reading.id == "workbuddy" { reading.numericUsedValue = 102 }
                        store.applyBalance(reading)
                    }
                }
                store.finishBalanceRefresh()
                let videoStale = VideoComputeState.stale("演示：刷新失败，保留上次读数")
                let videoState: VideoComputeState = scenario == "errors" ? .failed("演示：服务暂不可用")
                    : (scenario == "stale" ? videoStale : .ok)
                let expiry = now.addingTimeInterval(3600)
                let coins = scenario == "long-values" ? 123_456_789.1 : 10_093.4
                store.applyVideoCompute(VideoComputeSnapshot(generatedAt: now, lastAttemptAt: now, platforms: [
                    VideoPlatformReading(id: VideoPlatformReading.libtvID, title: VideoPlatformReading.libtvTitle,
                                         kind: .libtv, state: videoState, plan: "演示会员长套餐名称",
                                         balance: VideoBalance(points: 35_336, expiresAt: expiry, nextUpdateAt: expiry)),
                    VideoPlatformReading(id: VideoPlatformReading.xiaoyunqueID, title: VideoPlatformReading.xiaoyunqueTitle,
                                         kind: .xiaoyunque, state: videoState,
                                         balance: VideoBalance(points: 6_330, nextUpdateAt: expiry, updateIsEstimated: true)),
                    VideoPlatformReading(id: VideoPlatformReading.xinpianchangID, title: VideoPlatformReading.xinpianchangTitle,
                                         kind: .xinpianchang, state: videoState, plan: "演示创作空间",
                                         balance: VideoBalance(points: coins))
                ]))
                store.applyProjects(ProjectUsageDaySummary(projects: [ProjectUsageReading(directory: "/demo/project", projectName: "演示项目 · 长名称与大数值", totals: ProjectUsageTotals(inputTokens: 1234567890, outputTokens: 654321, reasoningTokens: 12000, cachedInputTokens: 400000, turnCount: 48, maximumTurnTokens: 100000), lastActivity: now)], sessionSwitchCount: 0))
                let iso = ISO8601DateFormatter()
                let radarJSON = """
                {"data":{"active_watch":{"reset_chance_percent":65,"forecast_window":"next 24 hours","observed_at":"\(iso.string(from: now))","expires_at":"\(iso.string(from: now.addingTimeInterval(3600)))","text":"Demonstration only: simulated public signal for layout review.","source":{}}},"meta":{"generated_at":"\(iso.string(from: now))"}}
                """
                let primary = try JSONDecoder().decode(ResetRadarSources.Primary.self, from: Data(radarJSON.utf8))
                store.applyRadar(ResetRadarSnapshot(primary: scenario == "errors" ? nil : primary, checkedAt: now, errors: scenario == "errors" ? ["演示：来源暂不可用"] : []))
                let leaderboardJSON = """
                {"data":[
                 {"id":"openai/gpt-6","name":"GPT-6","created":1770000000,"context_length":400000,"pricing":{"prompt":"0.000003","completion":"0.000012"},"architecture":{"output_modalities":["text"]},"description":"演示模型，仅供界面检查。"},
                 {"id":"anthropic/claude-opus-5.5","name":"Claude Opus 5.5","created":1770000000,"context_length":200000,"pricing":{"prompt":"0.000015","completion":"0.000075"},"architecture":{"output_modalities":["text"]},"description":"演示模型，仅供界面检查。"},
                 {"id":"google/gemini-4-pro","name":"Gemini 4 Pro","created":1770000000,"context_length":1000000,"pricing":{"prompt":"0.00000125","completion":"0.00001"},"architecture":{"output_modalities":["text"]},"description":"演示模型，仅供界面检查。"},
                 {"id":"deepseek/deepseek-v5","name":"DeepSeek V5","created":1770000000,"context_length":128000,"pricing":{"prompt":"0.0000003","completion":"0.0000012"},"architecture":{"output_modalities":["text"]},"description":"演示模型，仅供界面检查。"},
                 {"id":"meta/llama-5-405b","name":"Llama 5 405B","created":1770000000,"context_length":256000,"pricing":{"prompt":"0","completion":"0"},"architecture":{"output_modalities":["text"]},"description":"演示免费模型。"}
                ]}
                """
                let demoModels = try JSONDecoder().decode(OpenRouterModelsResponse.self, from: Data(leaderboardJSON.utf8)).data
                store.applyLeaderboard(demoModels, supplement: nil, now: now)
                let demoNews = [
                    NewsItem(id: "https://example.com/demo-news-1", title: "演示：OpenAI 发布新一代推理模型，长上下文任务明显提速",
                             url: URL(string: "https://example.com/demo-news-1")!, summary: "这是一条界面演示资讯，用来检查两行标题与两行摘要的排版，不来自真实来源。",
                             publishedAt: now.addingTimeInterval(-600), source: .openai),
                    NewsItem(id: "https://example.com/demo-news-2", title: "演示：开源模型在代码基准上追平闭源旗舰",
                             url: URL(string: "https://example.com/demo-news-2")!, summary: "演示摘要，说明多来源合并后的列表样式。",
                             publishedAt: now.addingTimeInterval(-3 * 3600), source: .huggingFace),
                    NewsItem(id: "https://example.com/demo-news-3", title: "演示：国内大模型团队发布多模态新品",
                             url: URL(string: "https://example.com/demo-news-3")!, summary: nil,
                             publishedAt: now.addingTimeInterval(-26 * 3600), source: .qbitai),
                    NewsItem(id: "https://example.com/demo-news-4", title: "演示：没有发布时间的条目排在列表末尾",
                             url: URL(string: "https://example.com/demo-news-4")!, summary: "演示摘要。",
                             publishedAt: nil, source: .hackerNews)
                ]
                store.applyNews(NewsSnapshot(items: scenario == "errors" ? [] : demoNews, checkedAt: now,
                                             failures: scenario == "errors" ? NewsSource.allCases.map(\.title) : ["The Verge AI"]))
                // 系统页演示数据：数值与应用名全是合成样本，不含任何真实进程、路径或 PID。
                let systemBroken = scenario == "errors"
                let demoApplications = [
                    SystemApplicationMetrics(id: "演示浏览器", displayName: "演示浏览器", processCount: 8, cpuPercent: 24.6, memoryBytes: 2_400_000_000, watts: 3.4),
                    SystemApplicationMetrics(id: "演示编辑器", displayName: "演示编辑器", processCount: 5, cpuPercent: 12.8, memoryBytes: 1_600_000_000, watts: 1.9),
                    SystemApplicationMetrics(id: "演示播放器", displayName: "演示播放器", processCount: 1, cpuPercent: 6.2, memoryBytes: 780_000_000, watts: 0.42),
                    SystemApplicationMetrics(id: "演示终端", displayName: "演示终端", processCount: 3, cpuPercent: 2.1, memoryBytes: 210_000_000, watts: 0.03),
                    SystemApplicationMetrics(id: "演示守护", displayName: "演示守护", processCount: 12, cpuPercent: 0.4, memoryBytes: 96_000_000, watts: nil),
                    SystemApplicationMetrics(id: "演示长名称应用 · 用于检查换行与截断", displayName: "演示长名称应用 · 用于检查换行与截断", processCount: 2, cpuPercent: 0.1, memoryBytes: 48_000_000, watts: 0.008)
                ]
                store.applySystemSnapshot(SystemMetricsSnapshot(
                    sampledAt: now,
                    cpu: SystemCPUMetrics(usedPercent: systemBroken ? nil : (scenario == "long-values" ? 99.4 : 42),
                                          totalCoreCount: 10, activeCoreCount: 8, load1Minute: systemBroken ? nil : 3.52),
                    memory: SystemMemoryMetrics(usedBytes: systemBroken ? nil : 11_400_000_000, totalBytes: 16_000_000_000),
                    disk: SystemDiskMetrics(usedBytes: 412_300_000_000, totalBytes: scenario == "long-values" ? 500_000_000_000 : 1_000_000_000_000),
                    network: SystemNetworkMetrics(downBytesPerSecond: systemBroken ? nil : 12_400_000,
                                                  upBytesPerSecond: systemBroken ? nil : 860_000),
                    thermal: SystemThermalMetrics(level: systemBroken ? .unavailable : .fair, isLowPowerMode: scenario == "stale"),
                    power: SystemPowerMetrics(hasBattery: true, chargePercent: systemBroken ? nil : 78, isCharging: true, isAvailable: !systemBroken),
                    processEnergy: SystemProcessEnergyMetrics(totalWatts: systemBroken ? nil : 5.8, readableProcessCount: systemBroken ? 0 : 412),
                    applications: systemBroken ? [] : demoApplications,
                    note: systemBroken ? SystemMetricsLogic.partialNote(missingCount: 4) : nil))
                let modes: [EnergyPanelMode]
                if CommandLine.arguments.contains("--projects-only") {
                    modes = [.projects]
                } else if CommandLine.arguments.contains("--overview-only") {
                    modes = [.balance]
                } else {
                    modes = [.balance, .quota, .projects, .trends, .system, .radar, .pricing, .leaderboard, .news]
                }
                for mode in modes {
                    for account in mode == .quota ? ["codex", "deepseek", "gemini", "doubao", "workbuddy", "workbuddyintl", "dumate", "qwenwork", "qoder", "trae"] : ["codex"] {
                        store.setMode(mode); store.selectAccount(account)
                        let root = VStack(spacing: 0) {
                            Text("演示数据 · 界面检查").font(.system(size: 11)).foregroundStyle(.secondary).padding(.top, 8)
                            EnergyDashboardView(store: store, refresh: {}, showMore: {}, collapse: {})
                        }.frame(width: 420, height: 540).background(EnergyVisualStyle.panelBackground)
                            .environment(\.colorScheme, dark ? .dark : .light)
                        let view = NSHostingView(rootView: root)
                        let frame = CGRect(x: 0, y: 0, width: 420, height: 540)
                        let window = NSWindow(contentRect: frame, styleMask: .borderless, backing: .buffered, defer: false)
                        window.isReleasedWhenClosed = false
                        window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
                        window.contentView = view; view.frame = frame
                        view.layoutSubtreeIfNeeded()
                        RunLoop.main.run(until: Date().addingTimeInterval(0.03))
                        view.layoutSubtreeIfNeeded()
                        let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
                        view.cacheDisplay(in: view.bounds, to: bitmap)
                        let name = "\(dark ? "dark" : "light")-\(mode.rawValue)-\(account)-\(scenario)-DEMO.png"
                        try bitmap.representation(using: .png, properties: [:])!.write(to: destination.appendingPathComponent(name))
                        print("PASS demonstration \(name)")
                        window.close()
                    }
                }
            }
        }
    }
}
