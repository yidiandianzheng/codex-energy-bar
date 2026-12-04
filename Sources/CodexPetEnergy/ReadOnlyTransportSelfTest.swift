import Foundation

/// 只读传输层回归：HTTP 请求行解析、路由表、响应构造与脱敏、MCP 工具表。
/// 不起真端口、不连真 socket —— 端到端由 scripts/test-api.sh 与 scripts/test-mcp.sh 覆盖。
@MainActor enum ReadOnlyTransportSelfTest {
    static func check(into failures: inout [String]) {
        func expect(_ value: Bool, _ text: String) { if !value { failures.append("transport: " + text) } }

        checkRequestLine(expect)
        checkRoutes(expect)
        checkPayloads(expect)
        checkSanitising(expect)
        checkMCPTools(expect)
    }

    // MARK: - HTTP 请求行

    private static func checkRequestLine(_ expect: (Bool, String) -> Void) {
        func head(_ text: String) -> LocalAPIServer.Head? {
            LocalAPIServer.parse(Data("\(text)\r\nHost: 127.0.0.1\r\n\r\n".utf8))
        }
        expect(head("GET /advice HTTP/1.1")?.path == "/advice", "a GET request line parses")
        expect(head("HEAD /health HTTP/1.1")?.method == "HEAD", "HEAD is recognised as a read method")
        expect(head("POST /status HTTP/1.1")?.method == "POST", "the method is reported so non-reads can be refused")
        expect(head("GET /usage/days?days=7 HTTP/1.1")?.query["days"] == "7", "query parameters parse")
        expect(head("GET /quota/ HTTP/1.1")?.path == "/quota", "a trailing slash is normalised")
        expect(head("GET %2Fquota HTTP/1.1")?.path == "/quota", "percent-encoded paths decode")
        expect(head("GARBUGE") == nil, "a malformed request line is rejected")
        expect(head("GET relative/path HTTP/1.1") == nil, "a path without a leading slash is rejected")
    }

    // MARK: - 路由表

    private static func checkRoutes(_ expect: (Bool, String) -> Void) {
        func routed(_ path: String, _ query: [String: String] = [:]) -> Routes.Request? {
            if case .ok(let request) = Routes.route(path: path, query: query) { return request }
            return nil
        }
        func refused(_ path: String, _ query: [String: String] = [:]) -> Bool {
            if case .badRequest = Routes.route(path: path, query: query) { return true }
            return false
        }
        func missing(_ path: String) -> Bool {
            if case .notFound = Routes.route(path: path, query: [:]) { return true }
            return false
        }
        expect(routed("/status")?.command == "status", "/status proxies the read-only status command")
        expect(routed("/advice")?.command == "advise", "/advice maps to advise")
        expect(routed("/quota")?.command == "quota" && routed("/quota")?.rawBody == false,
               "/quota returns JSON rather than a file body")
        expect(routed("/forecast")?.command == "forecast", "/forecast maps to forecast")
        expect(routed("/video")?.command == "video" && routed("/video")?.rawBody == false,
               "/video returns the video-compute JSON snapshot")
        expect(routed("/usage/days", ["days": "7"])?.value == "7", "days is passed through")
        expect(routed("/usage/days")?.value == "30", "days defaults to 30")
        expect(routed("/export/usage.csv")?.rawBody == true, "csv export returns the archive body")
        expect(routed("/export/usage.json")?.value == "json", "json export maps to the usage command")
        expect(refused("/usage/days", ["days": "0"]), "days=0 must be refused")
        expect(refused("/usage/days", ["days": "abc"]), "a non-numeric days value must be refused")
        // 写操作根本不在表里：HTTP 层没有任何命令能改状态。
        for path in ["/shutdown", "/move", "/refresh", "/night-watch", "/export/usage.xml"] {
            expect(missing(path), "\(path) must not be routed")
        }
        expect(Routes.paths.allSatisfy { $0.hasPrefix("/") }, "every documented endpoint starts with a slash")
        // 只读 API 的边界必须写死在常量里：19849、只绑回环、字段与 CLI 同源。
        expect(LocalAPI.defaultPort == 19_849, "the API port must stay 19849, clear of ClaudeBar")
        expect(LocalAPI.loopbackAddress == "127.0.0.1", "the API must bind loopback only")
        expect(LocalAPI.schemaVersion == ReadOnlyPayloads.schemaVersion,
               "the API envelope must share the CLI schema version")
        for path in ["/health", "/status", "/advice", "/quota", "/forecast", "/video", "/usage/days",
                     "/export/usage.json", "/export/usage.csv"] {
            expect(Routes.paths.contains { $0.hasPrefix(path) }, "\(path) must stay a documented endpoint")
        }
        expect(Set(Routes.paths).count == Routes.paths.count, "the route table must not repeat a path")
    }

    // MARK: - 响应构造

    private static func checkPayloads(_ expect: (Bool, String) -> Void) {
        let base = Date(timeIntervalSince1970: 1_762_560_000)
        let now = base.addingTimeInterval(1)
        let reset = base.addingTimeInterval(10_800)
        let weekly: TimeInterval = 7 * 86_400
        let directory = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("compute-ring-transport-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        func windowReading(_ id: String, _ title: String, remaining: Int, window: String,
                           windowTitle: String, durationMins: Int?) -> BalanceReading {
            BalanceReading(id: id, title: title, systemImage: "circle",
                           valueText: "\(remaining)", unitPrefix: nil, unitSuffix: "%",
                           caption: nil, detail: nil, percent: remaining,
                           windows: [BalanceWindowReading(id: window, title: windowTitle,
                                                           remainingPercent: remaining, resetAt: reset.addingTimeInterval(weekly),
                                                           isPrimary: true, durationMins: durationMins)],
                           state: .ok, sourceURL: nil, updatedAt: base)
        }
        let readings = [
            windowReading("codex", "Codex", remaining: 8, window: "weekly",
                          windowTitle: "账户 · 周额度", durationMins: 10_080),
            windowReading("gemini", "Gemini", remaining: 70, window: "weekly",
                          windowTitle: "账户 · 周额度", durationMins: 10_080),
            BalanceReading(id: "deepseek", title: "DeepSeek", systemImage: "circle",
                           valueText: "18.37", unitPrefix: "¥", unitSuffix: nil,
                           caption: nil, detail: nil, percent: nil, windows: [],
                           state: .ok, sourceURL: nil, updatedAt: base,
                           numericValue: 18.37, currency: "CNY"),
            BalanceReading(id: "qoder", title: "Qoder", systemImage: "circle",
                           valueText: "1,661", unitPrefix: nil, unitSuffix: nil,
                           caption: nil, detail: nil, percent: nil, windows: [],
                           state: .ok, sourceURL: nil, updatedAt: base, numericValue: 1_661),
        ]
        let controller = UsageInsightsController(persists: false, directory: directory)
        let insights = controller.record(readings: readings, projectTotals: nil, now: now)
        let advice = AIUsageAdvisor.advise(readings: readings, now: now, insights: insights)

        let advise = ReadOnlyPayloads.advice(insights: insights, advice: advice, readings: readings, now: now)
        expect(advise["ok"] as? Bool == true && advise["schemaVersion"] as? Int == 1,
               "advise keeps the ok / schemaVersion envelope")
        expect(advise["recommended"] as? String != "deepseek",
               "a cash-balance account must not be recommended as the alternative")
        expect((advise["headroom"] as? [String: Any])?["alternative"] as? String == "gemini",
               "the percentage account with real headroom should win")
        expect((advise["headroom"] as? [String: Any])?["constrainedWindowKey"] as? String == "codex:weekly",
               "advise must report the weekly window that triggered it")
        expect(advise["levels"] is [String: String], "levels stay a provider to label map")
        expect(advise["accounts"] is [[String: Any]], "advise carries the per-account metric breakdown")

        let quota = ReadOnlyPayloads.quota(insights: insights, readings: readings, now: now)
        let accounts = quota["accounts"] as? [[String: Any]] ?? []
        func account(_ id: String) -> [String: Any]? { accounts.first { $0["id"] as? String == id } }
        expect(account("codex")?["metric"] as? String == "window", "codex reads as a percentage window")
        expect(account("deepseek")?["metric"] as? String == "balance", "deepseek reads as a cash balance")
        expect(account("qoder")?["metric"] as? String == "points", "qoder reads as credits")
        expect(account("deepseek")?["crossAccountComparable"] as? Bool == false,
               "a balance account must not be cross-account comparable")
        expect((account("deepseek")?["balance"] as? [String: Any])?["runwayDays"] is NSNull,
               "without burn history the runway stays null instead of a fake percentage")
        expect((account("deepseek")?["balance"] as? [String: Any])?["text"] as? String != nil,
               "the balance keeps its own amount text")
        expect(account("codex")?["windows"] is [[String: Any]], "window accounts list their windows")
        let window = (account("codex")?["windows"] as? [[String: Any]])?.first
        expect(window?["windowLengthSeconds"] as? Double == weekly, "the weekly window reports seven days, not five hours")
        expect(quota["comparableAccountCount"] as? Int == 2, "only the two percentage accounts are comparable")

        let forecast = ReadOnlyPayloads.forecast(insights: insights)
        expect(forecast["windows"] is [[String: Any]], "forecast lists windows")
        expect(forecast["beforeResetCount"] is Int, "forecast counts the before-reset windows")

        let days = ReadOnlyPayloads.days(insights: insights, requested: 5_000)
        expect(days["requestedDays"] as? Int == 730, "the requested window is clamped to the retention limit")
        expect(days["series"] is [[String: Any]], "days returns a series")

        // 没有可推荐账户时必须给 null + 原因，而不是编一个。
        let empty = ReadOnlyPayloads.advice(insights: .empty, advice: .unavailable, readings: [], now: now)
        expect(empty["recommended"] is NSNull, "no readings means recommended null")
        expect(empty["reason"] as? String == "no-readings", "the reason is machine readable")
        let staleAdvice = ReadOnlyPayloads.advice(insights: insights, advice: advice, readings: readings,
                                                  now: base.addingTimeInterval(7_200))
        expect(staleAdvice["reason"] as? String == "readings-stale", "expired readings are reported as stale")

        // 视频算力与编程账户完全分开：单独一份 payload，只含 LibTV / 小云雀 / 新片场 AIGC，
        // 不出现 token、Cookie、路径或任何账户字段。
        let libtv = LibTVVideoComputeClient.makeReading(
            account: LibTVParsing.Account(plan: "至尊版VIP", rechargeUsablePower: 18, freeUsablePower: 20,
                                          totalPower: 50_620, usedPower: 15_284),
            power: LibTVParsing.MemberPower(memberPoints: 35_298, totalPoints: 50_500,
                                            expiresAt: Date(timeIntervalSince1970: 1_795_103_999),
                                            nextResetAt: Date(timeIntervalSince1970: 1_795_104_000),
                                            packageName: "至尊版VIP-50500积分 连续包年"),
            outcomes: VideoQuoteCatalog.libtv.map { definition in
                LibTVQuoteOutcome(definition: definition, sampleDurationSeconds: 5,
                                  sampleCost: 100, pointsPerSecond: 20)
            },
            now: now)
        // 与真实解析结果同形：seedance 资源下有 draft / standard 两档，只能靠「资源 + 权益类型」定位。
        let xiaoyunqueRates: [String: Double] = [
            "cc_biz_video_agent_seedance25_480p|draft": 9,
            "cc_biz_video_agent_wan3_480p": 7,
            "cc_biz_video_agent_wan3_720p": 14,
            "cc_biz_video_agent_wan3_1080p": 33,
        ]
        let xiaoyunque = XiaoyunqueReading.make(
            points: 6_330, memberPoints: 6_330, bonusPoints: 0,
            rates: xiaoyunqueRates,
            update: XiaoyunqueUpdateEstimate(latestGrantAt: Date(timeIntervalSince1970: 1_794_649_476),
                                             nextUpdateAt: Date(timeIntervalSince1970: 1_797_241_476)),
            now: now)
        let xinpianchang = XinpianchangVideoComputeClient.makeReading(
            credit: XinpianchangCredit(points: 10_093.4, plan: "个人空间"), state: .ok, now: now)
        let video = ReadOnlyPayloads.video(VideoComputeSnapshot(generatedAt: now, lastAttemptAt: now,
                                                                platforms: [libtv, xiaoyunque, xinpianchang]),
                                           now: now)
        expect(video["ok"] as? Bool == true && video["readOnly"] as? Bool == true,
               "video keeps the read-only envelope")
        let platforms = video["platforms"] as? [[String: Any]] ?? []
        expect(platforms.compactMap { $0["id"] as? String } == ["libtv", "xiaoyunque", "xinpianchang"],
               "video payload lists LibTV, Xiaoyunque then Xinpianchang with their stable ids")
        func platform(_ id: String) -> [String: Any]? {
            platforms.first { $0["id"] as? String == id }
        }
        expect((platform("libtv")?["balance"] as? [String: Any])?["points"] as? Int == 35_336,
               "video payload carries the LibTV usable points")
        expect((platform("xiaoyunque")?["balance"] as? [String: Any])?["points"] as? Int == 6_330,
               "video payload carries the Xiaoyunque usable points")
        expect((platform("xiaoyunque")?["balance"] as? [String: Any])?["updateIsEstimated"] as? Bool == true,
               "the Xiaoyunque update date is flagged as estimated")
        expect((platform("xiaoyunque")?["balance"] as? [String: Any])?["nextUpdateAt"] as? Int == 1_797_241_476,
               "video payload carries the estimated next update")
        expect(platform("xiaoyunque")?["state"] as? String == "ok",
               "a readable Xiaoyunque session reads as ok")
        expect((platform("xinpianchang")?["balance"] as? [String: Any])?["points"] as? Double == 10_093.4,
               "video payload carries the Xinpianchang creation coin balance")
        let videoText = String(data: (try? JSONSerialization.data(withJSONObject: video)) ?? Data(), encoding: .utf8) ?? ""
        expect(!videoText.contains("private@example.com") && !videoText.lowercased().contains("accesstoken"),
               "video payload never carries account or credential fields")
        expect(!videoText.contains("/Users/") && !videoText.contains("/Volumes/"),
               "video payload never carries local paths")
    }

    // MARK: - 脱敏

    private static func checkSanitising(_ expect: (Bool, String) -> Void) {
        expect(ReadOnlyPayloads.text("/Users/zheng/.codex/sessions/rollout.jsonl").contains("/Users/") == false,
               "local paths never leave the process")
        expect(ReadOnlyPayloads.text("Authorization: Bearer sk-abc123").contains("sk-abc123") == false,
               "credential material is dropped")
        expect(ReadOnlyPayloads.text(String(repeating: "啊", count: 400)).count <= ReadOnlyPayloads.textLimit + 1,
               "free text is length-capped")
        expect(ReadOnlyPayloads.text("5小时窗口剩 12%") == "5小时窗口剩 12%",
               "ordinary quota text passes through untouched")
        // 导出正文是「整段数据」：只许脱敏，不许截断——截一段会让 JSON / CSV 整份不可读，UTF-8 BOM 也会丢。
        let archiveBody = "\u{FEFF}" + String(repeating: "a", count: 400)
        expect(ReadOnlyPayloads.redactedText(archiveBody) == archiveBody,
               "an archive body keeps every byte, including the UTF-8 BOM")
        expect(ReadOnlyPayloads.redactedText(String(repeating: "x", count: 5_000)).count == 5_000,
               "export redaction has no length cap")
        expect(ReadOnlyPayloads.redactedText("/Users/zheng/usage.csv").contains("/Users/") == false,
               "an export body carrying a local path is still redacted")
        // CSV 的 BOM 会被 JSON 解析器吞掉，传输层按格式补回，且不能补成两个。
        expect(ReadOnlyPayloads.archiveText("date,source\r\n", format: "csv") == "\u{FEFF}date,source\r\n",
               "a csv archive body gets its UTF-8 BOM back")
        expect(ReadOnlyPayloads.archiveText("\u{FEFF}date,source", format: "csv") == "\u{FEFF}date,source",
               "an already-bommed csv body is not doubled")
        expect(ReadOnlyPayloads.archiveBody(text: "{\"days\":{}}", format: "json")
                   == Data("{\"days\":{}}".utf8),
               "a json archive body stays byte-exact")
        expect(ReadOnlyPayloads.archiveBody(text: "date\r\n", format: "csv").count
                   == Data("date\r\n".utf8).count + 3,
               "the csv body on the wire is BOM plus payload")
        let nested: [String: Any] = ["token": "abc", "nested": [["detail": "see /Volumes/SSD-1TB/private"],
                                                                 ["api_key": "k"]],
                                     "keep": 1]
        let clean = ReadOnlyPayloads.sanitized(nested) as? [String: Any] ?? [:]
        expect(clean["token"] == nil, "credential-shaped keys are removed")
        let items = clean["nested"] as? [[String: Any]] ?? []
        expect(items.first?["detail"] as? String != nil && (items.first?["detail"] as? String)?.contains("/Volumes/") == false,
               "nested strings are sanitised too")
        expect(items.last?.keys.contains("api_key") == false, "nested credential keys are removed")
        expect(clean["keep"] as? Int == 1, "numbers survive sanitising")
        expect(JSONSerialization.isValidJSONObject(clean), "the sanitised object is still serialisable")
        // 走完真实 JSON 线格式后再读一遍：字段名与 null 表达必须和内存里一致。
        let wire = (try? JSONSerialization.jsonObject(with: JSONSerialization.data(withJSONObject: clean)))
            as? [String: Any]
        expect(wire?["keep"] as? Int == 1, "the wire keeps ordinary numbers")
        expect((wire?["nested"] as? [[String: Any]])?.first?["detail"] is String,
               "sanitised strings stay strings on the wire")
        // 没有建议时 recommended / headroom 必须是真 null，而不是缺字段或空字符串。
        let empty = ReadOnlyPayloads.advice(insights: .empty, advice: .unavailable, readings: [], now: Date())
        let emptyWire = (try? JSONSerialization.jsonObject(with: JSONSerialization.data(withJSONObject: empty)))
            as? [String: Any]
        expect(emptyWire?["recommended"] is NSNull, "no recommendation must serialise to null")
        expect(emptyWire?["headroom"] is NSNull, "no headroom must serialise to null")
        expect((emptyWire?["accounts"] as? [Any])?.isEmpty == true, "no readings means an empty account list")
    }

    // MARK: - MCP

    private static func checkMCPTools(_ expect: (Bool, String) -> Void) {
        let names = MCPServer.toolNames
        expect(names == ["get_status", "get_advice", "get_quota", "get_forecast", "get_video_compute",
                         "get_usage_days", "export_usage"],
               "the MCP tool list is exactly the read-only set")
        expect(MCPServer.toolCommands == ["status", "advise", "quota", "forecast", "video", "days", "usage"],
               "MCP tools map one-to-one onto the read-only socket commands")
        expect(Set(MCPServer.toolCommands).isDisjoint(with: ["hide", "show", "refresh", "night-watch", "focus", "move"]),
               "no MCP tool may reach a state-changing command")
        let schemas = MCPServer.toolDescriptions.compactMap { $0["inputSchema"] as? [String: Any] }
        expect(schemas.count == names.count && schemas.allSatisfy { $0["type"] as? String == "object" },
               "every MCP tool publishes an object input schema")
        expect(schemas.allSatisfy { $0["additionalProperties"] as? Bool == false },
               "MCP schemas must reject unknown arguments")
        let export = MCPServer.toolDescriptions.first { $0["name"] as? String == "export_usage" }
        let format = ((export?["inputSchema"] as? [String: Any])?["properties"] as? [String: Any])?["format"] as? [String: Any]
        expect(format?["enum"] as? [String] == ["json", "csv"], "export_usage must only offer json / csv")
        let days = ((MCPServer.toolDescriptions.first { $0["name"] as? String == "get_usage_days" }?["inputSchema"] as? [String: Any])?["properties"] as? [String: Any])?["days"] as? [String: Any]
        expect(days?["minimum"] as? Int == 1 && days?["maximum"] as? Int == 730,
               "get_usage_days must publish the 1..730 range")
    }
}
