import Foundation

enum ResetRadarSelfTest {
    static func check(into failures: inout [String]) {
        func expect(_ value: Bool, _ message: String) { if !value { failures.append("radar: " + message) } }
        func decode<T: Decodable>(_ type: T.Type, _ json: String) -> T? {
            try? JSONDecoder().decode(type, from: Data(json.utf8))
        }
        checkNextPromise(into: &failures)
        let now = ResetRadarSources.date("2026-10-13T07:20:00Z")!
        let emptyJSON = #"{"data":{"latest_reset":null,"scheduled_reset":null,"active_watch":null},"meta":{"generated_at":"2026-10-13T07:19:00Z"}}"#
        var snapshot = ResetRadarSnapshot(primary: decode(ResetRadarSources.Primary.self, emptyJSON), checkedAt: now, errors: [])
        expect(snapshot.primaryIsFresh(now: now), "a recent successful source is fresh without an active watch")
        expect(snapshot.probability(now: now) == nil && snapshot.countdownTarget(now: now) == nil, "no watch must remain unknown, not zero")
        expect(snapshot.compactText(now: now) == "重置雷达 · 暂无预警", "successful empty source must not appear as a failure")
        expect(snapshot.compactText(now: now.addingTimeInterval(1801)) == "重置雷达 · 数据已过期", "sleeping app ages the source")
        snapshot.errors = ["Codex Resets 消息暂不可用"]
        expect(snapshot.compactText(now: now) == "暂无预警 · 消息待同步", "message failure does not disguise working watch service")
        snapshot.primary = nil
        snapshot.archive = decode(ResetRadarSources.Archive.self, #"{"events":[]}"#)
        expect(snapshot.compactText(now: now) == "消息已更新 · 预警待同步", "working archive is a partial success")
        snapshot.archive = nil
        expect(snapshot.compactText(now: now) == "重置雷达 · 同步失败", "both unavailable means a real failure")
        let watchJSON = #"{"data":{"latest_reset":null,"scheduled_reset":null,"active_watch":{"reset_chance_percent":75,"forecast_window":"next 24 hours","observed_at":"2026-10-13T07:10:00Z","expires_at":"2026-10-13T08:00:00Z","text":"Test source signal","source":{"url":"https://x.com/thsottiaux/status/1"}}},"meta":{"generated_at":"2026-10-13T07:19:00Z"}}"#
        snapshot = ResetRadarSnapshot(primary: decode(ResetRadarSources.Primary.self, watchJSON), checkedAt: now, errors: [])
        expect(snapshot.probability(now: now) == 75 && snapshot.forecastIsFresh(now: now), "use only source watch odds")
        expect(snapshot.probabilityTitle(now: now) == "24h预警", "preserve a 24h source window")
        snapshot.primary = decode(ResetRadarSources.Primary.self, watchJSON.replacingOccurrences(of: "next 24 hours", with: "next 48 hours"))
        expect(snapshot.probabilityTitle(now: now) == "来源预警", "never relabel a 48h watch as 24h")
        for invalid in ["null", "101", "-1"] {
            snapshot.primary = decode(ResetRadarSources.Primary.self, watchJSON.replacingOccurrences(of: ":75", with: ":" + invalid))
            expect(snapshot.probability(now: now) == nil, "missing or invalid source odds are not invented")
        }
        let scheduledJSON = #""scheduled_reset":{"status":"scheduled","scheduled_for":"2026-10-13T07:21:00Z","announced_at":"2026-10-13T07:00:00Z","reset_type":"regular","text":"Test only","source":{}}"#
        let officialJSON = watchJSON.replacingOccurrences(of: #""scheduled_reset":null"#, with: scheduledJSON)
        snapshot = ResetRadarSnapshot(primary: decode(ResetRadarSources.Primary.self, officialJSON), checkedAt: now, errors: [])
        expect(snapshot.usesOfficialConfirmation(now: now), "a valid third-party schedule remains available as an announcement")
        expect(snapshot.probability(now: now) == 75 && snapshot.probabilityTitle(now: now) == "24h预警",
               "source announcement does not replace independent model odds")
        expect(snapshot.probabilitySourceName(now: now) == "Codex Resets"
            && snapshot.probabilitySourceURL(now: now)?.absoluteString == "https://codex-resets.com/zh-CN",
               "prediction retains its actual source attribution")
        expect(snapshot.compactText(now: now) == "24h预警 75% · 来源预告 10/13 15:21 · 来源预告倒计时 00:01:00",
               "compact row carries the announced Beijing time and countdown")
        expect(snapshot.countdownText(now: now.addingTimeInterval(1)) == "来源预告倒计时 00:00:59", "official countdown updates every second")
        expect(snapshot.countdownText(now: now.addingTimeInterval(60)) == "时间已到·待确认", "deadline does not imply recovery")
        expect(snapshot.countdownTarget(now: now.addingTimeInterval(1801)) == nil, "stale status hides countdown")
        expect(snapshot.activeWatch(now: now.addingTimeInterval(3600)) == nil, "expired watch disappears")
        snapshot.primary = decode(ResetRadarSources.Primary.self,
                                  officialJSON.replacingOccurrences(of: "next 24 hours", with: "next 48 hours"))
        expect(snapshot.probability(now: now) == 75 && snapshot.probabilityTitle(now: now) == "来源预警",
               "announcement preserves the original forecast horizon")
        snapshot.primary = decode(ResetRadarSources.Primary.self, officialJSON.replacingOccurrences(of: ":75", with: ":null"))
        expect(snapshot.probability(now: now) == nil && snapshot.officialProbability(now: now) == nil, "announcement without odds never invents a probability")
        snapshot.primary = decode(ResetRadarSources.Primary.self,
                                  officialJSON.replacingOccurrences(of: #""status":"scheduled","#, with: ""))
        expect(snapshot.probability(now: now) == 75, "missing schedule status does not override forecast")
        // Cancelled, banked, undated, future-announced or long-past announcements are not confirmations.
        for json in [
            officialJSON.replacingOccurrences(of: #""status":"scheduled""#, with: #""status":"cancelled""#),
            officialJSON.replacingOccurrences(of: #""status":"scheduled""#, with: #""status":"completed""#),
            officialJSON.replacingOccurrences(of: "regular", with: "banked"),
            officialJSON.replacingOccurrences(of: "2026-10-13T07:21:00Z", with: "unknown"),
            officialJSON.replacingOccurrences(of: "2026-10-13T07:00:00Z", with: "2026-10-13T07:30:00Z"),
            officialJSON.replacingOccurrences(of: "2026-10-13T07:21:00Z", with: "2026-10-13T05:00:00Z")
                .replacingOccurrences(of: "2026-10-13T07:00:00Z", with: "2026-10-13T04:00:00Z"),
            officialJSON.replacingOccurrences(of: #""latest_reset":null"#,
                with: #""latest_reset":{"id":"done","reset_type":"regular","announced_at":"2026-10-13T07:19:00Z","text":"Done","source":{}}"#),
        ] {
            snapshot.primary = decode(ResetRadarSources.Primary.self, json)
            expect(!snapshot.usesOfficialConfirmation(now: now) && snapshot.countdownTarget(now: now) == nil
                && snapshot.scheduleText(now: now) == nil && snapshot.compactScheduleText(now: now) == nil,
                   "invalid announcements hide every schedule representation")
        }
        snapshot = ResetRadarSnapshot(primary: decode(ResetRadarSources.Primary.self,
            watchJSON.replacingOccurrences(of: ":75", with: ":100")), checkedAt: now, errors: [])
        expect(snapshot.probability(now: now) == 100 && snapshot.countdownTarget(now: now) == nil,
               "a probability without an official dated announcement never starts a countdown")
        snapshot = ResetRadarSnapshot(primary: decode(ResetRadarSources.Primary.self,
            officialJSON.replacingOccurrences(of: "2026-10-13T07:21:00Z", with: "2026-10-13T20:00:00Z")), checkedAt: now, errors: [])
        expect(snapshot.scheduleText(now: now) == "来源预告：10月14日 04:00（明天）", "source date converts across midnight in Beijing")
        expect(ResetRadarSources.safeLink("javascript:alert(1)") == nil, "external text is not executable")
        expect(ResetRadarSources.safeLink("file:///tmp/example") == nil, "source links cannot open local files")
        expect(ResetRadarSources.safeLink("https://x.com/thsottiaux/status/1") != nil, "public source links remain usable")
        snapshot = ResetRadarSnapshot(primary: decode(ResetRadarSources.Primary.self, watchJSON), checkedAt: now, errors: [])
        expect(snapshot.probabilitySourceName(now: now) == "Codex Resets", "probability is always attributed to selected main site")
        expect(snapshot.probabilitySourceURL(now: now)?.absoluteString == "https://codex-resets.com/zh-CN", "main site link is consistent")
        expect(snapshot.compactForecastDetail(now: now) == "观察至10/13 16:00", "watch expiry is labeled as observation, not a scheduled reset")
        let noOddsJSON = watchJSON.replacingOccurrences(of: ":75", with: ":null")
        snapshot.primary = decode(ResetRadarSources.Primary.self, noOddsJSON)
        expect(snapshot.probability(now: now) == nil && snapshot.activeWatch(now: now) != nil, "watch without odds remains useful evidence")
        expect(snapshot.compactText(now: now) == "重置观察 · 观察至10/13 16:00", "missing odds must not hide an active watch")
        expect(snapshot.countdownTarget(now: now) == nil, "observation deadline cannot start reset countdown")
        snapshot.primary = decode(ResetRadarSources.Primary.self, watchJSON)
        snapshot.errors = ["Codex Resets 预警暂不可用"]
        snapshot.checkedAt = now.addingTimeInterval(60)
        expect(snapshot.probability(now: now.addingTimeInterval(60)) == 75, "fresh retained source can survive a failed refresh")
        snapshot.checkedAt = now.addingTimeInterval(1801)
        expect(snapshot.probability(now: now.addingTimeInterval(1801)) == nil, "retry time cannot renew expired source metadata")
        snapshot.checkedAt = now
        for json in [watchJSON.replacingOccurrences(of: "2026-10-13T07:19:00Z", with: "2026-10-13T05:19:00Z"),
                     watchJSON.replacingOccurrences(of: "2026-10-13T07:19:00Z", with: "2026-10-14T07:19:00Z"),
                     watchJSON.replacingOccurrences(of: "2026-10-13T07:10:00Z", with: "2026-10-14T07:10:00Z"),
                     watchJSON.replacingOccurrences(of: "2026-10-13T08:00:00Z", with: "2026-10-13T07:09:00Z"),
                     watchJSON.replacingOccurrences(of: #""latest_reset":null"#, with: #""latest_reset":{"id":"done","reset_type":"regular","announced_at":"2026-10-13T07:19:00Z","text":"Done","source":{}}"#)] {
            snapshot.primary = decode(ResetRadarSources.Primary.self, json)
            expect(snapshot.activeWatch(now: now) == nil && snapshot.probability(now: now) == nil, "stale, future, reversed or completed watch is withheld")
        }
        let referenceJSON = #"{"updated_at":"2026-10-13T07:19:00Z","last_reset_at":"2026-10-13T06:00:00Z","probabilities":{"rounded_24h":45,"raw_24h":0.18},"confidence":"low"}"#
        snapshot = ResetRadarSnapshot(primary: decode(ResetRadarSources.Primary.self, emptyJSON),
            reference: decode(ResetReferenceForecast.self, referenceJSON), checkedAt: now, errors: [])
        expect(snapshot.probability(now: now) == 45 && !snapshot.isAveraged(now: now), "reference-only uses documented website display value, not raw baseline")
        expect(snapshot.probabilityTitle(now: now) == "24h预测" && snapshot.probabilitySourceName(now: now) == "codex-reset.com", "reference-only reading has its own label and attribution")
        snapshot.primary = nil
        expect(snapshot.probability(now: now) == 45, "reference works when primary request fails")
        snapshot.primary = decode(ResetRadarSources.Primary.self, watchJSON)
        expect(snapshot.probability(now: now) == 60 && snapshot.isAveraged(now: now), "75 and 45 receive equal weight")
        expect(snapshot.rawProbability(now: now) == 60 && snapshot.probabilityTitle(now: now) == "24h参考", "mean is explicitly a computed reference")
        expect(snapshot.probabilitySourceURL(now: now) == nil && snapshot.probabilitySourceName(now: now) == "双源平均", "mean cannot be attributed to just one website")
        snapshot.errors = ["codex-reset.com 参考暂不可用"]
        snapshot.checkedAt = now.addingTimeInterval(60)
        expect(snapshot.probability(now: now.addingTimeInterval(60)) == 60, "still-fresh cached input survives a failed request")
        snapshot.checkedAt = now.addingTimeInterval(1801)
        expect(snapshot.probability(now: now.addingTimeInterval(1801)) == nil, "a retry cannot renew expired source timestamps")
        snapshot.checkedAt = now
        snapshot.errors = []
        snapshot.primary = decode(ResetRadarSources.Primary.self, watchJSON.replacingOccurrences(of: "next 24 hours", with: "next 48 hours"))
        expect(snapshot.probability(now: now) == 75 && !snapshot.isAveraged(now: now), "different horizons are shown separately instead of averaged")
        expect(snapshot.probabilityTitle(now: now) == "来源预警", "48-hour input remains a source watch")
        snapshot.primary = decode(ResetRadarSources.Primary.self, watchJSON.replacingOccurrences(of: "next 24 hours", with: "next 124 hours"))
        expect(!snapshot.announcementIs24h(now: now), "124-hour text must not match 24 hours")
        snapshot.primary = decode(ResetRadarSources.Primary.self, watchJSON)
        for json in [referenceJSON.replacingOccurrences(of: ":45", with: ":101"),
                     referenceJSON.replacingOccurrences(of: ":45", with: ":-1"),
                     referenceJSON.replacingOccurrences(of: ":45", with: ":null"),
                     referenceJSON.replacingOccurrences(of: "rounded_24h", with: "undocumented_value"),
                     referenceJSON.replacingOccurrences(of: "2026-10-13T07:19:00Z", with: "2026-10-13T05:19:00Z"),
                     referenceJSON.replacingOccurrences(of: "2026-10-13T07:19:00Z", with: "2026-10-14T07:19:00Z"),
                     referenceJSON.replacingOccurrences(of: "2026-10-13T06:00:00Z", with: "2026-10-14T06:00:00Z")] {
            snapshot.reference = decode(ResetReferenceForecast.self, json)
            expect(snapshot.probability(now: now) == 75 && !snapshot.isAveraged(now: now), "invalid or stale reference falls back to primary instead of contributing zero")
        }
        snapshot.reference = decode(ResetReferenceForecast.self, referenceJSON)
        snapshot.primary = decode(ResetRadarSources.Primary.self, noOddsJSON)
        expect(snapshot.probability(now: now) == 45, "missing primary probability does not lower reference value")
        snapshot.primary = decode(ResetRadarSources.Primary.self, watchJSON.replacingOccurrences(of: ":75", with: ":0"))
        snapshot.reference = decode(ResetReferenceForecast.self, referenceJSON.replacingOccurrences(of: ":45", with: ":100"))
        expect(snapshot.isAveraged(now: now) && snapshot.probability(now: now) == 50, "an actual zero is a valid input, unlike missing data")
        snapshot.primary = decode(ResetRadarSources.Primary.self, officialJSON)
        snapshot.reference = decode(ResetReferenceForecast.self, referenceJSON)
        expect(snapshot.probability(now: now) == 60 && snapshot.isAveraged(now: now) && snapshot.probabilityTitle(now: now) == "24h参考",
               "source schedule leaves independent dual-source prediction intact")
        expect(snapshot.countdownText(now: now) == "来源预告倒计时 00:01:00", "the official announcement keeps its countdown next to the model value")
        snapshot.primary = decode(ResetRadarSources.Primary.self, emptyJSON)
        snapshot.reference = decode(ResetReferenceForecast.self, referenceJSON.replacingOccurrences(of: ":45", with: ":100"))
        expect(snapshot.countdownTarget(now: now) == nil, "reference probability cannot invent a scheduled time")
        snapshot.primary = decode(ResetRadarSources.Primary.self, watchJSON)
        snapshot.reference = decode(ResetReferenceForecast.self, referenceJSON.replacingOccurrences(of: "2026-10-13T06:00:00Z", with: "2026-10-13T07:11:00Z"))
        expect(snapshot.announcementProbability(now: now) == nil && snapshot.probability(now: now) == 45, "reference-confirmed reset invalidates an older primary watch")
        snapshot.primary = decode(ResetRadarSources.Primary.self, officialJSON)
        snapshot.reference = decode(ResetReferenceForecast.self, referenceJSON.replacingOccurrences(of: "2026-10-13T06:00:00Z", with: "2026-10-13T07:11:00Z"))
        expect(snapshot.countdownTarget(now: now) == nil, "a reset confirmed by reference also cancels an older primary announcement countdown")
        let laterPrimaryJSON = watchJSON.replacingOccurrences(of: #""latest_reset":null"#, with: #""latest_reset":{"id":"done","reset_type":"regular","announced_at":"2026-10-13T06:15:00Z","text":"Done","source":{}}"#)
        snapshot.primary = decode(ResetRadarSources.Primary.self, laterPrimaryJSON)
        snapshot.reference = decode(ResetReferenceForecast.self, referenceJSON)
        expect(snapshot.isAveraged(now: now), "observation and announcement minutes apart can describe the same completed reset")
        snapshot.reference = decode(ResetReferenceForecast.self, referenceJSON.replacingOccurrences(of: "2026-10-13T06:00:00Z", with: "2026-10-13T02:00:00Z"))
        expect(snapshot.probability(now: now) == 75 && !snapshot.isAveraged(now: now), "reference missing a newer reset cycle is excluded")
        // codex-reset.com headlines its published Tibo-commitment signal; the
        // app mirrors that value instead of substituting the cadence model.
        let commitmentJSON = #"{"mode":"announced","updated_at":"2026-10-13T07:19:00Z","last_reset_at":"2026-10-13T02:00:00Z","probabilities":{"rounded_24h":32,"rounded_48h":53,"signal_percent":93},"official_signal":{"at":"2026-10-13T04:00:00Z","signal_type":"dated_commitment","score":{"value":93},"window":{"label":"by 10 AM PT on Oct 13","target_at":"2026-10-13T20:00:00Z","time_zone":"America/Los_Angeles"}},"confidence":"low"}"#
        // 12/29 网页与顶层字段同时存在。日期平移至本组固定时钟。
        let jointFields = #""reset_outlook":{"scope":"global_or_new_banked","updated_at":"2026-10-13T07:19:00Z","probabilities":{"rounded_24h":25,"rounded_48h":44},"time_window":{"start_hour":4,"end_hour":7,"timezone":"UTC"},"confidence":"low"}"#
        let jointJSON = #"{"updated_at":"2026-10-13T07:19:00Z","last_reset_at":"2026-10-13T06:00:00Z","probabilities":{"rounded_24h":11,"rounded_48h":20},"time_window":{"start_hour":20,"end_hour":23,"timezone":"UTC"},"confidence":"medium",\#(jointFields)}"#
        var joint = ResetRadarSnapshot(reference: decode(ResetReferenceForecast.self, jointJSON), checkedAt: now, errors: [])
        expect(joint.probability(now: now) == 25 && joint.referenceProbability48h(now: now) == 44, "网页综合概率 25/44 优先于 11/20")
        expect(joint.referenceTimeWindowText(now: now)?.contains("12:00–15:00") == true && joint.confidenceText(now: now) == "模型置信度低", "高峰与置信度随综合模型")
        expect(joint.publicResetRailForecast(now: now).detail.contains("新增存储重置卡") && joint.countdownTarget(now: now) == nil, "综合历史概率不制造预告")
        joint.primary = decode(ResetRadarSources.Primary.self, officialJSON)
        expect(joint.probability(now: now) == 75 && !joint.isAveraged(now: now) && joint.countdownTarget(now: now) != nil, "全局预警和倒计时保留，不跨范围平均")
        joint.primary = nil
        joint.reference = decode(ResetReferenceForecast.self, "{" + jointFields + "," + commitmentJSON.dropFirst())
        expect(joint.probability(now: now) == 93 && joint.referenceProbability(now: now) == 25, "承诺信号优先于综合模型")
        joint.reference = decode(ResetReferenceForecast.self, jointJSON.replacingOccurrences(of: ":25,", with: ":101,"))
        expect(joint.probability(now: now) == nil && joint.referenceProbability48h(now: now) == 44, "无效综合窗口不混入顶层数字")
        joint.reference = decode(ResetReferenceForecast.self, jointJSON.replacingOccurrences(of: jointFields, with: jointFields.replacingOccurrences(of: "07:19", with: "06:10")))
        expect(joint.probability(now: now) == nil && joint.referenceTimeWindowText(now: now) == nil && joint.confidenceText(now: now) == nil, "综合预测单独过期")
        snapshot = ResetRadarSnapshot(primary: decode(ResetRadarSources.Primary.self, emptyJSON),
            reference: decode(ResetReferenceForecast.self, commitmentJSON), checkedAt: now, errors: [])
        expect(snapshot.commitmentProbability(now: now) == 93, "the source's committed-window signal is exposed as a reading")
        expect(snapshot.probability(now: now) == 93, "the headline commitment probability replaces the cadence model")
        expect(snapshot.probabilityTitle(now: now) == "承诺预测", "commitment odds are never relabelled as a 24h model")
        expect(snapshot.probabilitySourceName(now: now) == "codex-reset.com"
            && snapshot.probabilitySourceURL(now: now)?.absoluteString == "https://codex-reset.com/zh/",
               "commitment odds keep their actual source attribution")
        expect(snapshot.referenceProbability(now: now) == 32 && snapshot.referenceProbability48h(now: now) == 53,
               "the same response keeps its separate 24h/48h cadence readings")
        expect(snapshot.referenceHeadlineProbability(now: now) == 93, "source headline value prefers the commitment signal")
        expect(snapshot.commitmentWindowDescription(now: now) == "北京时间 10月14日 04:00（明天）前", "committed window is localized")
        expect(snapshot.compactForecastDetail(now: now) == "承诺至 10/14 04:00", "compact detail names the committed window")
        expect(snapshot.compactText(now: now) == "承诺预测 93% · 承诺至 10/14 04:00 · 承诺窗口倒计时 12:40:00",
               "compact row carries the commitment value and its own countdown")
        expect(!snapshot.isAveraged(now: now) && snapshot.usesReferenceProbability(now: now),
               "commitment odds are source-published, not an app-computed average")
        snapshot.primary = decode(ResetRadarSources.Primary.self,
            officialJSON.replacingOccurrences(of: "2026-10-13T07:21:00Z", with: "2026-10-13T20:00:00Z"))
        expect(snapshot.probability(now: now) == 93 && snapshot.usesOfficialConfirmation(now: now)
            && snapshot.compactText(now: now) == "承诺预测 93% · 来源预告 10/14 04:00 · 来源预告倒计时 12:40:00",
               "a dated source announcement keeps its own time and countdown next to the commitment odds")
        snapshot.primary = decode(ResetRadarSources.Primary.self, watchJSON)
        expect(snapshot.probability(now: now) == 93 && !snapshot.isAveraged(now: now),
               "a commitment signal outranks equal-window averaging instead of being averaged with it")
        snapshot.primary = decode(ResetRadarSources.Primary.self, emptyJSON)
        snapshot.reference = decode(ResetReferenceForecast.self, commitmentJSON.replacingOccurrences(of: "2026-10-13T02:00:00Z", with: "2026-10-12T06:00:00Z")
            .replacingOccurrences(of: "2026-10-13T04:00:00Z", with: "2026-10-12T04:00:00Z"))
        expect(snapshot.probability(now: now) == 32 && snapshot.commitmentProbability(now: now) == nil,
               "a reference reset completed after the promise resolves the commitment back to the cadence model")
        snapshot.reference = decode(ResetReferenceForecast.self, commitmentJSON.replacingOccurrences(of: "rounded_24h\":32", with: "rounded_24h\":null"))
        expect(snapshot.commitmentProbability(now: now) == 93 && snapshot.probability(now: now) == 93,
               "an invalid cadence number does not discard a valid commitment signal")
        for json in [
            commitmentJSON.replacingOccurrences(of: "\"value\":93", with: "\"value\":null")
                .replacingOccurrences(of: "\"signal_percent\":93", with: "\"signal_percent\":null"),
            commitmentJSON.replacingOccurrences(of: "\"value\":93", with: "\"value\":101"),
            commitmentJSON.replacingOccurrences(of: "\"value\":93", with: "\"value\":-1"),
            commitmentJSON.replacingOccurrences(of: "\"target_at\":\"2026-10-13T20:00:00Z\"", with: "\"target_at\":\"2026-10-13T03:00:00Z\""),
        ] {
            snapshot.reference = decode(ResetReferenceForecast.self, json)
            expect(snapshot.commitmentProbability(now: now) == nil && snapshot.probability(now: now) == 32,
                   "invalid or reversed commitment readings fall back to the cadence model")
        }
        snapshot.reference = decode(ResetReferenceForecast.self, commitmentJSON.replacingOccurrences(of: "2026-10-13T20:00:00Z", with: "2026-10-13T05:00:00Z"))
        expect(snapshot.commitmentProbability(now: now) == nil && snapshot.probability(now: now) == 32,
               "a commitment deadline more than two hours past is no longer a live probability")
        snapshot.primary = decode(ResetRadarSources.Primary.self, watchJSON.replacingOccurrences(of: #""latest_reset":null"#,
            with: #""latest_reset":{"id":"done","reset_type":"regular","announced_at":"2026-10-13T07:19:00Z","text":"Done","source":{}}"#))
        snapshot.reference = decode(ResetReferenceForecast.self, commitmentJSON.replacingOccurrences(of: "2026-10-13T02:00:00Z", with: "2026-10-13T07:19:30Z"))
        expect(snapshot.commitmentProbability(now: now) == nil, "a confirmed reset resolves the commitment instead of keeping its odds")
        snapshot.primary = decode(ResetRadarSources.Primary.self, emptyJSON)
        snapshot.reference = decode(ResetReferenceForecast.self, commitmentJSON.replacingOccurrences(of: "\"target_at\":\"2026-10-13T20:00:00Z\"", with: "\"target_at\":null"))
        expect(snapshot.commitmentProbability(now: now) == 93, "a promise without a deadline remains a valid source signal")
        expect(snapshot.compactText(now: now) == "承诺预测 93% · codex-reset.com", "a windowless promise stays attributed to its source")

        // ── 侧栏双预测：重置预测（公共额度）与福利预测（可存储重置卡）──
        // 现场代码把 banked 预告挡在 officialConfirmation 之外，明明有卡预告却只能显示「暂无」。
        let bankedScheduledJSON = #""scheduled_reset":{"status":"scheduled","scheduled_for":"2026-10-13T07:21:00Z","announced_at":"2026-10-13T07:00:00Z","reset_type":"banked","text":"Test banked","source":{"url":"https://x.com/example/status/2"}}"#
        let bankedJSON = emptyJSON.replacingOccurrences(of: #""scheduled_reset":null"#, with: bankedScheduledJSON)
        snapshot = ResetRadarSnapshot(primary: decode(ResetRadarSources.Primary.self, bankedJSON),
                                      checkedAt: now, errors: [])
        expect(snapshot.bankedConfirmation(now: now) != nil && snapshot.usesBankedConfirmation(now: now),
               "a valid banked announcement is exposed separately from regular resets")
        expect(snapshot.officialConfirmation(now: now) == nil && snapshot.scheduleText(now: now) == nil,
               "a banked announcement must never masquerade as a public quota reset")
        expect(snapshot.bankedRewardRailForecast(now: now).value == "预告 10/13 15:21",
               "the welfare row shows the announced Beijing time")
        expect(snapshot.bankedRewardRailForecast(now: now).detail.contains("Codex Resets")
            && snapshot.bankedRewardRailForecast(now: now).detail.contains("不代表个人已到账"),
               "welfare detail names the source and refuses a personal-arrival claim")
        expect(snapshot.publicResetRailForecast(now: now).value == "暂无预测",
               "a banked announcement does not become a public reset prediction")
        expect(snapshot.bankedRewardRailForecast(now: now.addingTimeInterval(60)).value == "到点 · 待确认",
               "a banked deadline becomes pending confirmation instead of a guaranteed credit")
        expect(snapshot.bankedConfirmation(now: now.addingTimeInterval(1801)) == nil,
               "expired source metadata removes the banked announcement")
        expect(snapshot.bankedConfirmation(now: now.addingTimeInterval(3 * 3600)) == nil,
               "a banked announcement more than two hours past its deadline is withdrawn")
        for json in [
            bankedJSON.replacingOccurrences(of: #""status":"scheduled""#, with: #""status":"cancelled""#),
            bankedJSON.replacingOccurrences(of: #""status":"scheduled""#, with: #""status":"completed""#),
            bankedJSON.replacingOccurrences(of: "2026-10-13T07:21:00Z", with: "unknown"),
            bankedJSON.replacingOccurrences(of: "2026-10-13T07:00:00Z", with: "2026-10-13T07:30:00Z"),
            bankedJSON.replacingOccurrences(of: #""latest_reset":null"#,
                with: #""latest_reset":{"id":"banked-done","reset_type":"banked","announced_at":"2026-10-13T07:19:00Z","text":"Done","source":{}}"#),
        ] {
            snapshot.primary = decode(ResetRadarSources.Primary.self, json)
            expect(snapshot.bankedConfirmation(now: now) == nil,
                   "cancelled, completed, undated, future or already-granted banked announcements are withdrawn")
        }
        snapshot.primary = decode(ResetRadarSources.Primary.self, bankedJSON.replacingOccurrences(of: #""latest_reset":null"#,
            with: #""latest_reset":{"id":"regular-done","reset_type":"regular","announced_at":"2026-10-13T07:19:00Z","text":"Done","source":{}}"#))
        expect(snapshot.bankedConfirmation(now: now) != nil,
               "a regular reset must not withdraw a banked reward announcement")
        snapshot.primary = decode(ResetRadarSources.Primary.self, officialJSON.replacingOccurrences(of: #""latest_reset":null"#,
            with: #""latest_reset":{"id":"banked-done","reset_type":"banked","announced_at":"2026-10-13T07:19:00Z","text":"Done","source":{}}"#))
        expect(snapshot.officialConfirmation(now: now) != nil && snapshot.bankedConfirmation(now: now) == nil,
               "a banked grant must not withdraw a public reset announcement")
        snapshot.primary = decode(ResetRadarSources.Primary.self,
            bankedJSON.replacingOccurrences(of: "banked", with: "promo"))
        expect(snapshot.bankedConfirmation(now: now) == nil && snapshot.officialConfirmation(now: now) == nil,
               "an unknown reset type is never guessed into either prediction")

        // 没有银行预告时，福利行只按公开消息给日期、距今天数和 30 天去重条数。
        let bankedArchiveJSON = #"""
        {"events":[
          {"tweet_id":"a","text":"banked a","announced_at":"2026-10-12T00:00:00Z","reset_type":"banked"},
          {"tweet_id":"a","text":"banked a duplicate","announced_at":"2026-10-12T00:00:00Z","reset_type":"banked"},
          {"tweet_id":"b","text":"banked b","announced_at":"2026-09-20T00:00:00Z","reset_type":"banked"},
          {"tweet_id":"c","text":"future","announced_at":"2026-10-14T00:00:00Z","reset_type":"banked"},
          {"tweet_id":"r","text":"regular","announced_at":"2026-10-12T00:00:00Z","reset_type":"regular"}
        ]}
        """#
        snapshot = ResetRadarSnapshot(primary: decode(ResetRadarSources.Primary.self, emptyJSON),
                                      archive: decode(ResetRadarSources.Archive.self, bankedArchiveJSON),
                                      checkedAt: now, errors: [])
        let stats = snapshot.bankedMessageStats(now: now)
        expect(stats.latest == ResetRadarSources.date("2026-10-12T00:00:00Z") && stats.count30d == 2,
               "public welfare stats deduplicate ids, exclude future times and other reset types")
        let noBanked = snapshot.bankedRewardRailForecast(now: now)
        expect(noBanked.value == "暂无预告" && noBanked.detail.contains("最近一次公开福利消息 10月12日 08:00")
            && noBanked.detail.contains("（1 天前）") && noBanked.detail.contains("近 30 天 2 条不同消息")
            && noBanked.detail.contains("仅为公开消息，非个人到账"),
               "an empty welfare forecast explains the latest public message without inventing odds")
        snapshot.archive = decode(ResetRadarSources.Archive.self, #"{"events":[]}"#)
        expect(snapshot.bankedRewardRailForecast(now: now).detail.contains("近 30 天暂无公开福利消息"),
               "no public welfare message stays an explicit unknown, not a fake zero-day prediction")
        snapshot.archive = decode(ResetRadarSources.Archive.self, bankedArchiveJSON.replacingOccurrences(
            of: "2026-10-12T00:00:00Z", with: "2026-08-01T00:00:00Z"))
        expect(snapshot.bankedMessageStats(now: now).count30d == 1,
               "messages older than 30 days fall out of the 30-day count but still date the latest message")

        // 公共重置行的窗口与概率：来源给什么窗口就写什么窗口，绝不把承诺窗口套成 24h。
        snapshot = ResetRadarSnapshot(primary: decode(ResetRadarSources.Primary.self, watchJSON),
                                      checkedAt: now, errors: [])
        expect(snapshot.publicResetRailForecast(now: now).value == "24h · 75%",
               "a 24h source watch keeps its own window in the rail")
        expect(snapshot.publicResetRailForecast(now: now).detail.contains("来源 Codex Resets")
            && snapshot.publicResetRailForecast(now: now).detail.contains("数据检查"),
               "the reset row detail keeps source and check time")
        snapshot.primary = decode(ResetRadarSources.Primary.self,
            watchJSON.replacingOccurrences(of: "next 24 hours", with: "next 48 hours"))
        expect(snapshot.publicResetRailForecast(now: now).value == "48h · 75%",
               "a 48h watch is never relabelled as 24h")
        snapshot = ResetRadarSnapshot(primary: decode(ResetRadarSources.Primary.self, emptyJSON),
            reference: decode(ResetReferenceForecast.self, referenceJSON), checkedAt: now, errors: [])
        expect(snapshot.publicResetRailForecast(now: now).value == "24h · 45%",
               "a reference-only reading shows its documented 24h value")
        snapshot.primary = decode(ResetRadarSources.Primary.self, watchJSON)
        snapshot.reference = decode(ResetReferenceForecast.self,
            referenceJSON.replacingOccurrences(of: #""rounded_24h":45"#, with: #""rounded_24h":45,"rounded_48h":20"#))
        expect(snapshot.publicResetRailForecast(now: now).value == "双源24h · 60%"
            && snapshot.publicResetRailForecast(now: now).detail.contains("48h 20%"),
               "an averaged 24h value is labelled as a computed dual-source reference")
        snapshot = ResetRadarSnapshot(primary: decode(ResetRadarSources.Primary.self, emptyJSON),
            reference: decode(ResetReferenceForecast.self, commitmentJSON), checkedAt: now, errors: [])
        let commitmentRail = snapshot.publicResetRailForecast(now: now)
        expect(commitmentRail.value == "承诺 · 93%",
               "a commitment signal keeps its committed-window label")
        expect(commitmentRail.detail.contains("48h 53%（独立节奏模型）")
            && commitmentRail.detail.contains("承诺窗口至 10月14日 04:00"),
               "the detail keeps the independent 48h value and the committed deadline")
        snapshot = ResetRadarSnapshot(primary: decode(ResetRadarSources.Primary.self, emptyJSON),
                                      checkedAt: now, errors: [])
        expect(snapshot.publicResetRailForecast(now: now).value == "暂无预测",
               "a synced empty source says no prediction rather than 0%")
        snapshot.primary = decode(ResetRadarSources.Primary.self,
            watchJSON.replacingOccurrences(of: ":75", with: ":0"))
        snapshot.reference = nil
        expect(snapshot.publicResetRailForecast(now: now).value == "24h · 0%",
               "a real published 0% is shown as 0%, unlike missing data")
        snapshot = ResetRadarSnapshot(primary: decode(ResetRadarSources.Primary.self, watchJSON),
                                      checkedAt: now, errors: ["Codex Resets 消息暂不可用"])
        expect(snapshot.publicResetRailForecast(now: now).value == "24h · 75%",
               "a partial source failure keeps the valid prediction instead of blanking it")
        snapshot = ResetRadarSnapshot(primary: nil, checkedAt: now, errors: ["Codex Resets 预警暂不可用"])
        expect(snapshot.publicResetRailForecast(now: now).value == "同步失败"
            && snapshot.bankedRewardRailForecast(now: now).value == "同步失败",
               "a failed sync is shown as a data state, not as a zero probability")
        snapshot = ResetRadarSnapshot(primary: decode(ResetRadarSources.Primary.self, emptyJSON),
                                      checkedAt: now.addingTimeInterval(-1801), errors: [])
        expect(snapshot.publicResetRailForecast(now: now).value == "数据已过期"
            && snapshot.bankedRewardRailForecast(now: now).value == "数据已过期",
               "an old snapshot expires after 30 minutes instead of renewing itself")

        // ── 2026-12-26 真实样本：同一条帖子同时宣布「上一轮完成」与「下一轮预告」──
        // 站点把 latest_reset / scheduled_reset / official_signal 写成同一个 id 和同一时刻，
        // 旧逻辑用 >= 把它们当成「预告已被完成」而整块撤下。
        let realStatus = #"""
        {"data":{"latest_reset":{"id":"2136595292728484104","reset_type":"regular","announced_at":"2026-12-25T22:49:48.000Z","text":"Mostly propagated. Second reset landing tomorrow by 4pm PST.","source":{}},"scheduled_reset":{"id":"2136595292728484104","status":"scheduled","reset_type":"regular","announced_at":"2026-12-25T22:49:48.000Z","scheduled_for":"2026-12-27T00:00:00.000Z","text":"Mostly propagated. Second reset landing tomorrow by 4pm PST.","source":{}},"active_watch":null},"meta":{"generated_at":"2026-12-26T15:42:03.136Z"}}
        """#
        let realForecast = #"""
        {"mode":"announced","updated_at":"2026-12-26T15:40:48.503Z","last_reset_at":"2026-12-25T22:49:12.000Z","probabilities":{"rounded_24h":10,"rounded_48h":19,"signal_percent":93},"official_signal":{"tweet_id":"2136595292728484104","at":"2026-12-25T22:49:48.000Z","signal_type":"dated_commitment","score":{"value":93},"window":{"label":"by 4 PM PT on Dec 26","target_at":"2026-12-27T00:00:00.000Z","end_at":"2026-12-27T00:00:00.000Z","time_zone":"America/Los_Angeles"}},"time_window":{"start_hour":20,"end_hour":23,"label":"8 PM - 11 PM","timezone":"UTC"},"confidence":"medium"}
        """#
        let realNow = ResetRadarSources.date("2026-12-26T15:42:03Z")!
        let realTarget = ResetRadarSources.date("2026-12-27T00:00:00Z")!
        snapshot = ResetRadarSnapshot(primary: decode(ResetRadarSources.Primary.self, realStatus),
            reference: decode(ResetReferenceForecast.self, realForecast), checkedAt: realNow, errors: [])
        expect(snapshot.usesOfficialConfirmation(now: realNow), "同帖的未来窗口不能被自己的完成时间取消")
        expect(snapshot.countdownTarget(now: realNow) == realTarget, "同帖预告的未来时刻重新给出倒计时")
        expect(snapshot.commitmentProbability(now: realNow) == 93, "同帖的 93% 承诺信号不能被自己取消")
        expect(snapshot.probability(now: realNow) == 93 && snapshot.probabilityTitle(now: realNow) == "承诺预测",
               "主显 93% 承诺窗口，而不是 10% 的节奏模型")
        expect(snapshot.referenceProbability(now: realNow) == 10 && snapshot.referenceProbability48h(now: realNow) == 19,
               "10/19 保留为独立的节奏模型读数")
        expect(snapshot.publicResetRailForecast(now: realNow).value == "承诺 · 93%",
               "侧栏主行同步显示承诺 93%")
        let realRail = snapshot.publicResetRailForecast(now: realNow)
        expect(realRail.detail.contains("24h 10%（独立节奏模型）") && realRail.detail.contains("48h 19%（独立节奏模型）"),
               "10/19 在说明里明确标为独立节奏模型")
        expect(realRail.alert && realRail.detail.contains("来源更新"), "侧栏主行带提醒标记与来源更新时间")
        expect(realRail.alertText == "93% 12/27 08:00前", "侧栏红行给出短提示")
        expect(snapshot.scheduleText(now: realNow) == "来源预告：12月27日 08:00（明天）",
               "预告按北京时间显示日期与今天/明天")
        expect(snapshot.commitmentWindowDescription(now: realNow) == "北京时间 12月27日 08:00（明天）前",
               "承诺窗口按北京时间写明“前”")
        expect(snapshot.countdownValue(now: realNow) == "08:17:57", "承诺窗口给出实时倒计时")
        expect(snapshot.alertPercentText(now: realNow) == "93%" && snapshot.alertWindowText(now: realNow) == "12/27 08:00 前",
               "严格大于 80 的主预测给出提醒百分比与窗口")
        expect(snapshot.referenceTimeWindowText(now: realNow)?.contains("12月27日 04:00–07:00") == true
            && snapshot.referenceTimeWindowText(now: realNow)?.contains("非确定重置时刻") == true,
               "UTC 20–23 的历史参考时段换算为北京时间且限定日期")
        // 同帖放行只认「同 id + 同一时刻 + 明确未来时间」：不做时间容差，也不猜缺 id。
        let differentIDStatus = realStatus
            .replacingOccurrences(of: #""id":"2136595292728484104","reset_type":"regular""#,
                                  with: #""id":"latest-without-preview-id","reset_type":"regular""#)
            .replacingOccurrences(of: #""id":"2136595292728484104","status":"scheduled""#,
                                  with: #""id":"preview-without-latest-id","status":"scheduled""#)
        snapshot.primary = decode(ResetRadarSources.Primary.self, differentIDStatus)
        expect(!snapshot.usesOfficialConfirmation(now: realNow) && snapshot.commitmentProbability(now: realNow) == nil,
               "id 不同即使同一时刻也按后续完成撤回，不猜同帖")
        // 不同 id、完成只晚 1 秒的真实完成必须撤回（中间版 300 秒容差会漏掉）。
        let oneSecondLaterStatus = realStatus.replacingOccurrences(
            of: #""id":"2136595292728484104","reset_type":"regular","announced_at":"2026-12-25T22:49:48.000Z""#,
            with: #""id":"different-completion-post","reset_type":"regular","announced_at":"2026-12-25T22:49:49.000Z""#)
        snapshot = ResetRadarSnapshot(primary: decode(ResetRadarSources.Primary.self, oneSecondLaterStatus),
            reference: decode(ResetReferenceForecast.self, realForecast), checkedAt: realNow, errors: [])
        expect(!snapshot.usesOfficialConfirmation(now: realNow) && snapshot.commitmentProbability(now: realNow) == nil
            && snapshot.countdownTarget(now: realNow) == nil,
               "不同 id 晚 1 秒的完成也要撤下预告与承诺")
        // 同 id 但完成时刻晚 1 秒，同样不是同帖同时刻，必须撤回。
        let sameIDLaterStatus = realStatus.replacingOccurrences(
            of: #""id":"2136595292728484104","reset_type":"regular","announced_at":"2026-12-25T22:49:48.000Z""#,
            with: #""id":"2136595292728484104","reset_type":"regular","announced_at":"2026-12-25T22:49:49.000Z""#)
        snapshot = ResetRadarSnapshot(primary: decode(ResetRadarSources.Primary.self, sameIDLaterStatus),
            reference: decode(ResetReferenceForecast.self, realForecast), checkedAt: realNow, errors: [])
        expect(!snapshot.usesOfficialConfirmation(now: realNow) && snapshot.commitmentProbability(now: realNow) == nil,
               "同 id 但完成时刻晚 1 秒仍按后续完成撤回")
        // reference 的 last_reset_at 晚于预告即撤回；原始样本早 36 秒，不放宽。
        let lastResetLaterForecast = realForecast.replacingOccurrences(
            of: "2026-12-25T22:49:12.000Z", with: "2026-12-25T22:49:49.000Z")
        snapshot = ResetRadarSnapshot(primary: decode(ResetRadarSources.Primary.self, realStatus),
            reference: decode(ResetReferenceForecast.self, lastResetLaterForecast), checkedAt: realNow, errors: [])
        expect(!snapshot.usesOfficialConfirmation(now: realNow) && snapshot.commitmentProbability(now: realNow) == nil,
               "last_reset_at 晚于预告即撤回预告与承诺")
        // 预告缺少明确未来时间时，同帖也不放行（scheduled_for 等于 announced_at）。
        let noFutureStatus = realStatus.replacingOccurrences(
            of: "2026-12-27T00:00:00.000Z", with: "2026-12-25T22:49:48.000Z")
        snapshot = ResetRadarSnapshot(primary: decode(ResetRadarSources.Primary.self, noFutureStatus),
            reference: decode(ResetReferenceForecast.self, realForecast), checkedAt: realNow, errors: [])
        expect(!snapshot.usesOfficialConfirmation(now: realNow), "没有明确未来时间的普通预告不放行")
        // 真正更晚的后续完成仍要撤下预告与承诺。
        var laterStatus = realStatus.replacingOccurrences(
            of: #""id":"2136595292728484104","reset_type":"regular","announced_at":"2026-12-25T22:49:48.000Z""#,
            with: #""id":"later-completion","reset_type":"regular","announced_at":"2026-12-26T20:00:00.000Z""#)
        laterStatus = laterStatus.replacingOccurrences(of: "2026-12-26T15:42:03.136Z", with: "2026-12-26T20:30:00.000Z")
        let laterForecast = realForecast.replacingOccurrences(of: "2026-12-26T15:40:48.503Z",
                                                              with: "2026-12-26T20:30:00.000Z")
            .replacingOccurrences(of: "2026-12-25T22:49:12.000Z", with: "2026-12-26T20:00:00.000Z")
        let laterNow = ResetRadarSources.date("2026-12-26T20:30:00Z")!
        snapshot = ResetRadarSnapshot(primary: decode(ResetRadarSources.Primary.self, laterStatus),
            reference: decode(ResetReferenceForecast.self, laterForecast), checkedAt: laterNow, errors: [])
        expect(!snapshot.usesOfficialConfirmation(now: laterNow) && snapshot.commitmentProbability(now: laterNow) == nil
            && snapshot.countdownTarget(now: laterNow) == nil,
               "真后续完成帖仍撤下旧预告与承诺")
        expect(snapshot.probability(now: laterNow) == 10 && snapshot.alert(now: laterNow) == nil,
               "撤下承诺后回到独立节奏模型，不误报高概率")
        // 过点即停止醒目提醒：now >= target 即撤回，承诺仍留到宽限期，但不再用 93% 催办。
        let atTarget = realTarget
        let atTargetStatus = realStatus.replacingOccurrences(of: "2026-12-26T15:42:03.136Z", with: "2026-12-27T00:00:00.000Z")
        let atTargetForecast = realForecast.replacingOccurrences(of: "2026-12-26T15:40:48.503Z", with: "2026-12-27T00:00:00.000Z")
        snapshot = ResetRadarSnapshot(primary: decode(ResetRadarSources.Primary.self, atTargetStatus),
            reference: decode(ResetReferenceForecast.self, atTargetForecast), checkedAt: atTarget, errors: [])
        expect(snapshot.probability(now: atTarget) == 93 && snapshot.alert(now: atTarget) == nil
            && snapshot.publicResetRailForecast(now: atTarget).alert == false,
               "now >= target 即撤回醒目提醒（恰好到点也不提醒）")
        let afterTarget = ResetRadarSources.date("2026-12-27T00:01:00Z")!
        let pastStatus = realStatus.replacingOccurrences(of: "2026-12-26T15:42:03.136Z", with: "2026-12-27T00:00:30.000Z")
        let pastForecast = realForecast.replacingOccurrences(of: "2026-12-26T15:40:48.503Z", with: "2026-12-27T00:00:30.000Z")
        snapshot = ResetRadarSnapshot(primary: decode(ResetRadarSources.Primary.self, pastStatus),
            reference: decode(ResetReferenceForecast.self, pastForecast), checkedAt: afterTarget, errors: [])
        expect(snapshot.probability(now: afterTarget) == 93 && snapshot.alert(now: afterTarget) == nil,
               "承诺窗口到点后停止醒目提醒，避免误称确定到账")
        // 同一天时短提示省略日期，只写「93% 08:00前」。
        let sameDayMoment = ResetRadarSources.date("2026-12-26T23:00:00Z")!
        let sameDayStatus = realStatus.replacingOccurrences(of: "2026-12-26T15:42:03.136Z", with: "2026-12-26T23:00:00.000Z")
        let sameDayForecast = realForecast.replacingOccurrences(of: "2026-12-26T15:40:48.503Z", with: "2026-12-26T23:00:00.000Z")
        snapshot = ResetRadarSnapshot(primary: decode(ResetRadarSources.Primary.self, sameDayStatus),
            reference: decode(ResetReferenceForecast.self, sameDayForecast), checkedAt: sameDayMoment, errors: [])
        expect(snapshot.alertShortText(now: sameDayMoment) == "93% 08:00前",
               "北京时间当天截止时红行短提示只写时分")
        // 过期数据既不给提醒，也不留倒计时。
        let expiredNow = realNow.addingTimeInterval(1801)
        snapshot = ResetRadarSnapshot(primary: decode(ResetRadarSources.Primary.self, realStatus),
            reference: decode(ResetReferenceForecast.self, realForecast), checkedAt: realNow, errors: [])
        expect(snapshot.alert(now: expiredNow) == nil && snapshot.countdownTarget(now: expiredNow) == nil,
               "过期来源数据不提醒、不倒计时")
        // 只有承诺、没有来源预告时，倒计时仍独立可用（口径写承诺窗口）。
        snapshot = ResetRadarSnapshot(primary: decode(ResetRadarSources.Primary.self, emptyJSON),
            reference: decode(ResetReferenceForecast.self, realForecast), checkedAt: realNow, errors: [])
        expect(snapshot.countdownTarget(now: realNow) == realTarget
            && snapshot.countdownText(now: realNow)?.hasPrefix("承诺窗口倒计时") == true,
               "承诺窗口独立提供倒计时")
        // 北京时间的今天/明天随跨日变化。
        expect(ResetRadarSnapshot.deadlineText(realTarget, now: realNow) == "12月27日 08:00（明天）",
               "跨日前显示明天")
        let sameDayNow = ResetRadarSources.date("2026-12-26T17:00:00Z")!
        expect(ResetRadarSnapshot.deadlineText(realTarget, now: sameDayNow) == "12月27日 08:00（今天）",
               "跨日后同一时刻显示今天")
        // 提醒阈值严格大于 80：80 不提醒，81 提醒。
        snapshot = ResetRadarSnapshot(primary: decode(ResetRadarSources.Primary.self,
            watchJSON.replacingOccurrences(of: ":75", with: ":80")), checkedAt: now, errors: [])
        expect(snapshot.alert(now: now) == nil, "恰好 80% 不触发醒目提醒")
        snapshot.primary = decode(ResetRadarSources.Primary.self,
            watchJSON.replacingOccurrences(of: ":75", with: ":81"))
        expect(snapshot.alert(now: now)?.percent == 81 && snapshot.alertPercentText(now: now) == "81%",
               "81% 触发醒目提醒")

        expect(ResetRadarHTTP.retryDate("1200", now: now) == now.addingTimeInterval(1200), "Retry-After seconds are respected")
        expect(ResetRadarHTTP.retryDate("Tue, 13 Oct 2026 08:00:00 GMT", now: now) == ResetRadarSources.date("2026-10-13T08:00:00Z"), "Retry-After HTTP date is respected")
        expect(ResetRadarHTTP.retryDate("invalid", now: now) == now.addingTimeInterval(60), "invalid retry header uses minimum polling interval")
        var tracking = CompactPointerTracking(start: CGPoint(x: 0, y: 0), target: .radar)
        tracking.update(to: CGPoint(x: 5, y: 0))
        expect(tracking.finish(at: CGPoint(x: 0, y: 0), target: .radar) == nil, "radar shares drag versus click arbitration")
    }

    // 12/27：一站记 06:33:59，另一站记 09:20:27。新预告在 09:21:52，只有一站给出截止。
    private static func checkNextPromise(into failures: inout [String]) {
        let now = ResetRadarSources.date("2026-12-27T04:22:00Z")!
        let deadline = ResetRadarSources.date("2026-12-28T00:00:00Z")!
        let primary = #"{"meta":{"generated_at":"2026-12-27T04:21:00Z"},"data":{"latest_reset":{"id":"done","announced_at":"2026-12-27T01:20:27Z","reset_type":"regular","text":"","source":{}},"scheduled_reset":{"id":"next","status":"scheduled","reset_type":"regular","announced_at":"2026-12-27T01:21:52Z","scheduled_for":"2026-12-28T00:00:00Z","text":"","source":{}}}}"#
        let reference = #"{"mode":"announced","updated_at":"2026-12-27T04:21:49Z","last_reset_at":"2026-12-26T22:33:59Z","probabilities":{"signal_percent":83,"rounded_24h":10,"rounded_48h":20},"official_signal":{"tweet_id":"next","at":"2026-12-27T01:21:52Z","signal_type":"promise","score":{"value":83},"window":null}}"#
        func sample(_ status: String, _ forecast: String) -> ResetRadarSnapshot {
            let decoder = JSONDecoder()
            return ResetRadarSnapshot(primary: try? decoder.decode(ResetRadarSources.Primary.self, from: Data(status.utf8)),
                reference: try? decoder.decode(ResetReferenceForecast.self, from: Data(forecast.utf8)), checkedAt: now, errors: [])
        }
        let next = sample(primary, reference)
        if next.probability(now: now) != 83 || next.alert(now: now)?.target != deadline ||
            next.alertShortText(now: now) != "83% 12/28 08:00前" || next.referenceProbability(now: now) != nil {
            failures.append("radar: fresh next promise must survive prior reset disagreement without reviving old cadence")
        }
        for wrong in [reference.replacingOccurrences(of: "next", with: "other"),
                      reference.replacingOccurrences(of: "01:21:52", with: "01:21:53"),
                      reference.replacingOccurrences(of: "04:21:49", with: "03:40:00"),
                      reference.replacingOccurrences(of: "04:21:49", with: "01:10:00")] {
            if sample(primary, wrong).alert(now: now) != nil { failures.append("radar: unrelated or stale promise") }
        }
        for invalid in [primary.replacingOccurrences(of: "01:20:27", with: "01:22:00"),
                        primary.replacingOccurrences(of: #""scheduled""#, with: #""cancelled""#)] {
            if sample(invalid, reference).alert(now: now) != nil { failures.append("radar: completed or cancelled next promise") }
        }
        let atDeadline = deadline.addingTimeInterval(1)
        let due = sample(primary.replacingOccurrences(of: "2026-12-27T04:21:00Z", with: "2026-12-28T00:00:00Z"),
                         reference.replacingOccurrences(of: "2026-12-27T04:21:49Z", with: "2026-12-28T00:00:00Z"))
        var refreshed = due
        refreshed.checkedAt = atDeadline
        if refreshed.alert(now: atDeadline) != nil { failures.append("radar: due promise no longer warns") }
    }
}
