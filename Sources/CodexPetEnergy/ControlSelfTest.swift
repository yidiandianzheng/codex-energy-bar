import Foundation

@MainActor enum ControlSelfTest {
    static func check(into failures: inout [String]) {
        func expect(_ value: Bool, _ text: String) { if !value { failures.append("control: " + text) } }
        expect((try? EnergyCLIRequest.parse(["show", "radar"]))?.value == "radar", "radar CLI routing")
        expect((try? EnergyCLIRequest.parse(["show", "trends"]))?.value == "trends", "trends CLI routing")
        expect((try? EnergyCLIRequest.parse(["show", "system"]))?.value == "system", "system CLI routing")
        expect((try? EnergyCLIRequest(command: "show", value: "system").validated())?.value == "system", "validate show system over IPC")
        expect((try? EnergyCLIRequest.parse(["export", "json"]))?.value == "json", "export JSON CLI routing")
        expect((try? EnergyCLIRequest.parse(["export", "csv"]))?.value == "csv", "export CSV CLI routing")
        expect((try? EnergyCLIRequest(command: "export", value: "csv").validated())?.value == "csv", "validate export over IPC")
        expect((try? EnergyCLIRequest.parse(["export", "xml"])) == nil, "reject unknown export format")
        expect(DashboardTab.tab(for: .trends) == .trends, "trends tab maps to itself")
        expect(DashboardTab.trends.defaultMode == .trends, "trends tab opens the trends page")
        expect(EnergyRefreshRequest.forPage(.trends, accountID: "codex") == EnergyRefreshRequest(), "trends page triggers no network refresh")
        expect((try? EnergyCLIRequest.parse(["show", "pricing"]))?.value == "pricing", "pricing CLI routing")
        expect((try? EnergyCLIRequest.parse(["focus", "start"]))?.value == "start", "focus CLI routing")
        expect((try? EnergyCLIRequest.parse(["focus", "later"])) == nil, "reject invalid focus action")
        expect((try? EnergyCLIRequest(command: "focus", value: "skip").validated())?.value == "skip", "validate focus over IPC")
        expect((try? EnergyCLIRequest.parse(["size", "0"]))?.value == "level0", "size 0 is the smallest preset")
        expect((try? EnergyCLIRequest.parse(["size", "5"]))?.value == "level5", "six size presets")
        expect((try? EnergyCLIRequest.parse(["form", "rail"]))?.value == "rail", "form CLI routing")
        expect((try? EnergyCLIRequest(command: "form", value: "bar").validated())?.value == "bar", "validate form over IPC")
        for args in [["size", "6"], ["size", "-1"], ["move", "nan", "1"], ["move", "inf", "2"], ["show", "unknown"],
                     ["show", "system", "extra"], ["form", "float"], ["form"], ["status", "extra"], ["shell", "anything"]] {
            expect((try? EnergyCLIRequest.parse(args)) == nil, "reject invalid input \(args)")
        }
        expect((try? EnergyCLIRequest(command: "size", value: "level9").validated()) == nil, "validate IPC size independently")
        expect((try? EnergyCLIRequest(command: "form", value: "float").validated()) == nil, "validate IPC form independently")
        // 只读数据命令：advise / quota / forecast / days / usage。
        expect((try? EnergyCLIRequest.parse(["advise"]))?.command == "advise", "advise CLI routing")
        expect((try? EnergyCLIRequest.parse(["quota"]))?.command == "quota", "quota CLI routing")
        expect((try? EnergyCLIRequest.parse(["forecast"]))?.command == "forecast", "forecast CLI routing")
        expect((try? EnergyCLIRequest.parse(["days"]))?.value == nil, "days defaults to no argument")
        expect((try? EnergyCLIRequest.parse(["days", "7"]))?.value == "7", "days accepts a count")
        expect((try? EnergyCLIRequest.parse(["usage", "csv"]))?.value == "csv", "usage CSV CLI routing")
        expect((try? EnergyCLIRequest(command: "days", value: "730").validated())?.value == "730",
               "validate the retention limit over IPC")
        expect((try? EnergyCLIRequest(command: "days").validated())?.command == "days",
               "an omitted day count stays omitted")
        expect((try? EnergyCLIRequest(command: "usage", value: "json").validated())?.value == "json",
               "validate usage over IPC")
        for args in [["advise", "extra"], ["quota", "extra"], ["forecast", "extra"],
                     ["days", "0"], ["days", "731"], ["days", "abc"], ["days", "1", "2"],
                     ["usage", "xml"], ["usage"], ["usage", "json", "csv"]] {
            expect((try? EnergyCLIRequest.parse(args)) == nil, "reject invalid input \(args)")
        }
        for value in ["0", "-1", "731", "abc", ""] {
            expect((try? EnergyCLIRequest(command: "days", value: value).validated()) == nil,
                   "validate the days range independently")
        }
        expect((try? EnergyCLIRequest(command: "usage", value: "xml").validated()) == nil,
               "validate the usage format independently")
        // api / mcp 是进程级命令：绝不进 socket 请求表，否则远端脚本能拉起服务。
        for args in [["api", "start"], ["api", "stop"], ["api", "status"], ["mcp"]] {
            expect((try? EnergyCLIRequest.parse(args)) == nil, "\(args) must not be a socket command")
        }
        expect(EnergyCLI.help.contains("energyctl advise") && EnergyCLI.help.contains("energyctl api start|stop|status")
               && EnergyCLI.help.contains("energyctl mcp"), "help must list the read-only transports")
        expect(EnergyCLI.help.contains("127.0.0.1:19849"), "help must state the loopback address and port")
        // 形态只是 compact 的一个维度：默认横条，可切到竖条，重复设置保持稳定。
        let formStore = SelfTest.makeStore()
        expect(formStore.panelForm == .bar, "panel form defaults to the bar")
        expect(formStore.mode == .compact, "panel form must not introduce a new mode")
        formStore.setPanelForm(.rail)
        expect(formStore.panelForm == .rail && formStore.mode == .compact, "panel form switches without changing mode")
        formStore.setPanelForm(.rail)
        expect(formStore.panelForm == .rail, "reselecting the same form is stable")
        // Countdown, pricing and focus share one fixed-height status strip, so
        // toggling any combination of them must never resize the compact window.
        for size in CompactPanelSize.allCases {
            let baseline = EnergyPanelLayout.size(for: .compact, compactSize: size)
            for showsCountdown in [false, true] {
                for showsPricing in [false, true] {
                    for showsFocus in [false, true] {
                        let variant = EnergyPanelLayout.size(for: .compact, compactSize: size,
                                                            showsCountdown: showsCountdown,
                                                            showsPricing: showsPricing,
                                                            showsFocus: showsFocus)
                        expect(abs(variant.height - baseline.height) < 0.01 && abs(variant.width - baseline.width) < 0.01,
                               "fixed status strip keeps the compact size (countdown: \(showsCountdown), pricing: \(showsPricing), focus: \(showsFocus), \(size.rawValue))")
                    }
                }
            }
        }
        let now = Date()
        let format = ISO8601DateFormatter()
        let json = """
        {"data":{"scheduled_reset":{"scheduled_for":"\(format.string(from: now.addingTimeInterval(3600)))","announced_at":"\(format.string(from: now.addingTimeInterval(-60)))","reset_type":"regular","text":"Test","source":{}},"active_watch":{"reset_chance_percent":100,"forecast_window":"24h","observed_at":"\(format.string(from: now.addingTimeInterval(-30)))","expires_at":"\(format.string(from: now.addingTimeInterval(300)))","text":"Test","source":{}}},"meta":{"generated_at":"\(format.string(from: now))"}}
        """
        guard let primary = try? JSONDecoder().decode(ResetRadarSources.Primary.self, from: Data(json.utf8)) else {
            failures.append("control: fixture decode failed"); return
        }
        let snapshot = ResetRadarSnapshot(primary: primary, checkedAt: now, errors: [])
        let store = SelfTest.makeStore(now: now)
        store.applyRadar(snapshot)
        expect(store.showsResetCountdown, "eligible snapshot expands countdown row")
        expect(snapshot.compactScheduleText(now: now)?.hasPrefix("来源预告") == true, "probability row retains scheduled date")
        store.updateCountdownVisibility(now: now.addingTimeInterval(301))
        expect(store.showsResetCountdown, "an official announcement outlives the watch that carried it")
        store.updateCountdownVisibility(now: now.addingTimeInterval(1801))
        expect(!store.showsResetCountdown, "a stale source removes the row without another network response")
        store.applyRadar(snapshot)
        store.applyRadar(ResetRadarSnapshot(checkedAt: now, errors: []))
        expect(!store.showsResetCountdown, "withdrawn schedule removes row")
    }
}
