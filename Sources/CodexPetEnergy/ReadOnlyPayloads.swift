import Foundation

// CLI（energyctl advise / quota / forecast / days / usage）、本地 HTTP API 与 MCP
// 三条只读通道共用的响应构造器。字段只在这里定义一次，三条通道读到的内容完全同源，
// 避免出现「面板显示 A、脚本读到 B」的口径漂移。
// 约束：只读、不写文件、不发网络请求；自由文本统一过脱敏，
// 绝不带出 token、Cookie、API key、项目路径与会话正文。

enum ReadOnlyPayloads {
    static let schemaVersion = 1
    /// 自由文本字段的最大长度：够写完「剩多少、什么时候重置」，
    /// 又不至于把上游报错里夹带的长串整段带出来。
    static let textLimit = 200

    // MARK: - advise

    /// 调度建议。没有可推荐的账户时 `recommended` 为 null，并给出机器可读的 `reason`。
    static func advice(insights: UsageInsightsSnapshot, advice: UsageAdvice,
                       readings: [BalanceReading], now: Date) -> [String: Any] {
        let reason = adviceReason(advice: advice, readings: readings, now: now)
        var payload: [String: Any] = [
            "ok": true,
            "schemaVersion": schemaVersion,
            "generatedAt": epoch(insights.generatedAt),
            "recommended": advice.recommendedID.map { $0 as Any } ?? NSNull(),
            "headline": text(advice.headline),
            "detail": text(advice.detail),
            "levels": advice.levels.mapValues { $0.title },
            "headroom": headroomJSON(insights.headroom) ?? NSNull(),
            "constraint": constraintJSON(insights.constraint) ?? NSNull(),
            "waitHint": constraintJSON(insights.windowWaitHint, includeSwitch: false) ?? NSNull(),
            "accounts": readings.map { accountJSON($0, insights: insights, now: now) },
        ]
        payload["reason"] = reason
        return payload
    }

    private static func adviceReason(advice: UsageAdvice, readings: [BalanceReading],
                                     now: Date) -> String {
        guard readings.isEmpty == false else { return "no-readings" }
        guard readings.contains(where: { isUsableState($0.state) }) else { return "readings-unavailable" }
        guard readings.contains(where: { $0.isFresh(at: now) }) else { return "readings-stale" }
        return advice.recommendedID == nil ? "no-recommendation" : "ok"
    }

    /// `energyctl status` 内联的精简版：省掉 accounts 明细，其余字段与 advise 完全同源。
    static func adviceSummary(insights: UsageInsightsSnapshot, advice: UsageAdvice,
                              readings: [BalanceReading], now: Date) -> [String: Any] {
        var payload = self.advice(insights: insights, advice: advice, readings: readings, now: now)
        payload.removeValue(forKey: "accounts")
        return payload
    }

    /// 归档正文以字符串承载：socket / HTTP / MCP 共用这一条只读通道，
    /// 由各传输层再决定 Content-Type（CSV 的 UTF-8 BOM 会原样保留）。
    static func usagePayload(insights: UsageInsightsSnapshot, format: String) -> [String: Any]? {
        guard let export = usage(insights: insights, format: format) else { return nil }
        return ["ok": true, "schemaVersion": schemaVersion,
                "generatedAt": epoch(insights.generatedAt),
                "format": format, "contentType": export.contentType,
                "content": String(decoding: export.body, as: UTF8.self)]
    }

    // MARK: - quota

    /// 每个账户的额度语义：窗口 / 余额 / 积分 / 不可用，四类分开表达，互不换算。
    static func quota(insights: UsageInsightsSnapshot, readings: [BalanceReading],
                      now: Date) -> [String: Any] {
        ["ok": true, "schemaVersion": schemaVersion,
         "generatedAt": epoch(insights.generatedAt),
         "accountCount": readings.count,
         "comparableAccountCount": insights.metrics.values.filter { $0.isCrossAccountComparable }.count,
         "accounts": readings.map { accountJSON($0, insights: insights, now: now) }]
    }

    // MARK: - forecast

    /// 每个窗口的耗尽预测 + 节奏。窗口长度按真实值给出，不再假设 5 小时。
    static func forecast(insights: UsageInsightsSnapshot) -> [String: Any] {
        let keys = Set(insights.forecasts.keys).union(insights.pace.keys).sorted()
        let windows: [[String: Any]] = keys.map { key in
            let length = insights.windowLength(for: key)
            let provider = key.split(separator: ":", maxSplits: 1).first.map(String.init) ?? key
            let window = insights.metrics[provider]?.windows.first { $0.key == key }
            return ["windowKey": key,
                    "title": text(insights.title(for: key)),
                    "windowLengthSeconds": length.map { $0 as Any } ?? NSNull(),
                    "windowLengthText": text(QuotaPaceVerdict.lengthText(length)),
                    "usedPercent": window.map { $0.usedPercent as Any } ?? NSNull(),
                    "remainingPercent": window.map { $0.remainingPercent as Any } ?? NSNull(),
                    "resetAt": window?.resetAt.map { $0.timeIntervalSince1970 as Any } ?? NSNull(),
                    "forecast": forecastJSON(insights.forecasts[key]) ?? NSNull(),
                    "pace": insights.pace[key].map(paceJSON) ?? NSNull()]
        }
        return ["ok": true, "schemaVersion": schemaVersion,
                "generatedAt": epoch(insights.generatedAt),
                "beforeResetCount": insights.beforeResetCount,
                "windows": windows]
    }

    // MARK: - video

    /// 视频算力：与编程账户完全分开的只读快照。payload 由纯模型构造，
    /// 这里再递归过一遍脱敏，保证 CLI 返回也不会带出 token / 路径 / 账户字段。
    static func video(_ snapshot: VideoComputeSnapshot, now: Date) -> [String: Any] {
        sanitized(VideoComputePayload.build(snapshot, now: now)) as? [String: Any]
            ?? ["ok": false, "schemaVersion": schemaVersion, "error": "视频算力响应序列化失败"]
    }

    /// `energyctl status` 内联的精简版：平台状态、积分 / 到期与倒计时（含小云雀预计更新）；完整报价走 `video`。
    static func videoSummary(_ snapshot: VideoComputeSnapshot, now: Date) -> [String: Any] {
        sanitized(VideoComputePayload.summary(snapshot, now: now)) as? [String: Any]
            ?? ["ok": false, "schemaVersion": schemaVersion]
    }

    // MARK: - days / usage

    /// 每日归档：只有聚合数字，没有项目路径与会话正文。
    static func days(insights: UsageInsightsSnapshot, requested: Int) -> [String: Any] {
        let limit = min(max(requested, 1), 730)
        let series = UsageHistoryStore.series(insights.archive, days: limit, now: insights.generatedAt)
        return ["ok": true, "schemaVersion": schemaVersion,
                "generatedAt": epoch(insights.generatedAt),
                "requestedDays": limit, "dayCount": series.count,
                "pricingRevision": insights.archive.pricingRevision,
                "series": series.map(dayJSON)]
    }

    private static func dayJSON(_ day: UsageHistoryDay) -> [String: Any] {
        let observations = day.observations.keys.sorted().compactMap { day.observations[$0] }
        return ["date": day.date, "totalTokens": day.totalTokens, "totalTurns": day.totalTurns,
                "sources": day.sources, "models": day.models,
                "totalCostUSD": day.totalCostUSD, "hasUnpriced": day.hasUnpriced,
                "observations": observations.map { item in
                    ["source": item.source, "model": item.model,
                     "inputTokens": item.inputTokens, "outputTokens": item.outputTokens,
                     "cachedInputTokens": item.cachedInputTokens, "totalTokens": item.totalTokens,
                     "turnCount": item.turnCount, "samples": item.samples,
                     "costUSD": item.costUSD.map { $0 as Any } ?? NSNull(),
                     "cacheHitPercent": item.cacheHitPercent.map { $0 as Any } ?? NSNull()]
                }]
    }

    /// 归档正文。导出层类型上只吃 UsageHistoryArchive，碰不到凭据与路径。
    static func usage(insights: UsageInsightsSnapshot, format: String) -> (contentType: String, body: Data)? {
        switch format {
        case "json":
            guard let data = UsageHistoryExport.jsonData(insights.archive) else { return nil }
            return ("application/json; charset=utf-8", data)
        case "csv":
            return ("text/csv; charset=utf-8", Data(UsageHistoryExport.csvText(insights.archive).utf8))
        default:
            return nil
        }
    }

    // MARK: - 片段

    static func accountJSON(_ reading: BalanceReading, insights: UsageInsightsSnapshot,
                            now: Date) -> [String: Any] {
        let metric = insights.metrics[reading.id]
        var item: [String: Any] = [
            "id": reading.id,
            "title": text(reading.title),
            "state": stateName(reading.state),
            "value": [reading.unitPrefix, reading.valueText, reading.unitSuffix].compactMap { $0 }.joined(),
            "caption": text(reading.caption ?? ""),
            "detail": reading.detail.map { text($0) } ?? NSNull(),
            "lastSuccessAt": reading.updatedAt.map { $0.timeIntervalSince1970 as Any } ?? NSNull(),
            "fresh": reading.isFresh(at: now),
            "metric": metric?.title ?? "unavailable",
            // 跨账户调度只看这一位：余额与积分永远是 false，不参与「建议改用 X」。
            "crossAccountComparable": metric?.isCrossAccountComparable ?? false,
        ]
        switch metric {
        case .windows(let windows):
            item["windows"] = windows.map { windowJSON($0) }
        case .balance(let estimate):
            item["balance"] = balanceJSON(estimate, valueText: reading.valueText)
        case .points(let points):
            item["points"] = ["amount": points.amount.map { $0 as Any } ?? NSNull(),
                              "valueText": text(points.valueText),
                              "cycleText": points.cycleText.map { text($0) } ?? NSNull()]
        case .unavailable(let reason):
            item["unavailableReason"] = reason.rawValue
            item["unavailableText"] = text(reason.title)
        case nil:
            // 快照里还没有这个账户（例如刚加进来还没采样）：按读数状态给原因，绝不给 0%。
            let reason = QuotaSemantics.availabilityReason(for: reading, now: now)
            item["unavailableReason"] = reason.rawValue
            item["unavailableText"] = text(reason.title)
        }
        return item
    }

    private static func windowJSON(_ window: QuotaWindowSample) -> [String: Any] {
        ["key": window.key, "id": window.key.split(separator: ":", maxSplits: 1).dropFirst().first.map(String.init) ?? window.key,
         "title": text(window.title),
         "usedPercent": window.usedPercent, "remainingPercent": window.remainingPercent,
         "windowLengthSeconds": window.windowLength.map { $0 as Any } ?? NSNull(),
         "windowLengthText": text(QuotaPaceVerdict.lengthText(window.windowLength)),
         "longWindow": QuotaForecastEngine.isLongWindow(window),
         "resetAt": window.resetAt.map { $0.timeIntervalSince1970 as Any } ?? NSNull(),
         "forecast": forecastJSON(window.forecast) ?? NSNull()]
    }

    private static func balanceJSON(_ estimate: QuotaBalanceEstimate, valueText: String?) -> [String: Any] {
        ["amount": estimate.amount, "currency": estimate.currency,
         "dailyBurn": estimate.dailyBurn.map { $0 as Any } ?? NSNull(),
         "runwayDays": estimate.runwayDays.map { $0 as Any } ?? NSNull(),
         "sampleCount": estimate.sampleCount,
         "unavailableReason": estimate.unavailableReason.map { $0.rawValue as Any } ?? NSNull(),
         "unavailableText": estimate.unavailableReason.map { text($0.title) } ?? NSNull(),
         // 估不出来就只报余额 + 「无法估算」，绝不换算成百分比余量。
         "text": text(QuotaSemantics.balanceText(estimate, formatted: valueText))]
    }

    static func headroomJSON(_ advice: QuotaHeadroomAdvice?) -> [String: Any]? {
        guard let advice else { return nil }
        return ["constrained": advice.constrainedProvider,
                "alternative": advice.alternativeProvider,
                "constrainedRemaining": advice.constrainedRemaining,
                "alternativeRemaining": advice.alternativeRemaining,
                "constrainedWindowKey": advice.constrainedWindowKey,
                "alternativeWindowKey": advice.alternativeWindowKey,
                "reason": advice.reason.rawValue]
    }

    private static func constraintJSON(_ constraint: QuotaWindowConstraint?,
                                       includeSwitch: Bool = true) -> [String: Any]? {
        guard let constraint else { return nil }
        var item: [String: Any] = [
            "provider": constraint.provider,
            "windowKey": constraint.windowKey,
            "windowTitle": text(constraint.windowTitle),
            "usedPercent": constraint.usedPercent,
            "remainingPercent": constraint.remainingPercent,
            "resetAt": constraint.resetAt.map { $0.timeIntervalSince1970 as Any } ?? NSNull(),
            "windowLengthSeconds": constraint.windowLength.map { $0 as Any } ?? NSNull(),
            "reason": constraint.reason.rawValue,
        ]
        if includeSwitch { item["allowsCrossAccountSwitch"] = constraint.allowsCrossAccountSwitch }
        return item
    }

    static func forecastJSON(_ forecast: QuotaExhaustionForecast?) -> [String: Any]? {
        guard let forecast else { return nil }
        switch forecast {
        case .beforeReset(let exhaustAt, let resetAt, let rate):
            return ["state": "beforeReset", "exhaustAt": exhaustAt.timeIntervalSince1970,
                    "resetAt": resetAt.timeIntervalSince1970, "burnRatePerMinute": rate]
        case .afterReset(let resetAt, let rate):
            return ["state": "afterReset", "resetAt": resetAt.timeIntervalSince1970,
                    "burnRatePerMinute": rate]
        case .unknown(let reason):
            return ["state": "unknown", "reason": reason.rawValue, "reasonText": text(reason.title)]
        }
    }

    private static func paceJSON(_ pace: QuotaPaceVerdict) -> [String: Any] {
        ["label": pace.label, "title": text(pace.title),
         "elapsedPercent": pace.elapsedPercent, "delta": pace.delta,
         "windowLengthSeconds": pace.windowLength.map { $0 as Any } ?? NSNull(),
         "windowLengthText": text(pace.windowLengthText)]
    }

    // MARK: - 工具

    private static func epoch(_ date: Date) -> Any {
        date == .distantPast ? NSNull() : date.timeIntervalSince1970 as Any
    }

    static func isUsableState(_ state: BalanceState) -> Bool {
        if case .ok = state { return true }
        return false
    }

    static func stateName(_ state: BalanceState) -> String {
        switch state {
        case .ok: return "ok"
        case .loading: return "loading"
        case .unconfigured: return "unconfigured"
        case .failed: return "failed"
        case .stale: return "stale"
        }
    }

    /// 截断 + 常见凭据 / 本机路径脱敏。额度文案本来不含这些，这里兜住上游意外带出的串。
    static func text(_ value: String) -> String { text(value, limit: textLimit) }

    /// `limit == nil` 时只脱敏、不截断：导出正文（JSON / CSV 归档）截一段就整份都不合法了。
    /// 这类「整段就是数据」的字段走这条口子。
    static func redactedText(_ value: String) -> String { text(value, limit: nil) }

    /// 归档 CSV 正文按约定以 UTF-8 BOM 开头，而 Foundation 的 JSON 解析器会把字符串值
    /// 开头的 BOM 当空白吞掉。传输层因此按格式自己补回，而不是指望解析结果。
    static func archiveText(_ value: String, format: String) -> String {
        let body = value.hasPrefix("\u{FEFF}") ? String(value.dropFirst()) : value
        return format == "csv" ? "\u{FEFF}" + body : body
    }

    static func archiveBody(text value: String, format: String) -> Data {
        Data(archiveText(value, format: format).utf8)
    }

    private static func text(_ value: String, limit: Int?) -> String {
        var out = value
        for marker in ["/Users/", "/Volumes/", "~/"] where out.contains(marker) {
            out = "[已脱敏路径]"
            break
        }
        for secret in ["Bearer ", "api_key=", "apiKey=", "API_KEY=", "token=", "access_token=",
                       "Cookie:", "Authorization:", "sk-"] where out.contains(secret) {
            out = "[已脱敏]"
            break
        }
        if let limit, out.count > limit {
            out = String(out.prefix(limit)) + "…"
        }
        return out
    }

    /// 递归清洗整份响应。HTTP API 是本机端口，比终端输出更容易被别的东西读到，
    /// 所以 status / export 这类上游字段也要走同一道脱敏，而不是靠约定。
    static func sanitized(_ value: Any) -> Any {
        switch value {
        case let string as String: return text(string)
        case let object as [String: Any]:
            var out: [String: Any] = [:]
            out.reserveCapacity(object.count)
            for (key, item) in object {
                if secretKeys.contains(key.lowercased()) { continue }
                out[key] = sanitized(item)
            }
            return out
        case let array as [Any]: return array.map(sanitized)
        case is NSNull: return value
        case let number as NSNumber: return number
        default: return String(describing: value)
        }
    }

    /// 明确不可能出现在只读接口里的字段，即使上游误带也直接丢掉。
    private static let secretKeys: Set<String> = [
        "token", "accesstoken", "refreshtoken", "apikey", "api_key", "authorization",
        "cookie", "cookies", "password", "secret", "sessiontext", "prompt", "commandline",
    ]
}
