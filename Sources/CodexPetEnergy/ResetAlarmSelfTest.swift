import Foundation

enum ResetAlarmSelfTest {
    static func check(into failures: inout [String]) {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let iso = ISO8601DateFormatter()
        let suite = "ring.alarm.tests." + UUID().uuidString
        let prefs = UserDefaults(suiteName: suite)!
        defer { prefs.removePersistentDomain(forName: suite) }
        let history = ResetAlarmHistory(prefs)
        func expect(_ p: Bool, _ msg: String) { if !p { failures.append("Alarm: " + msg) } }
        func event(percent: Double?, remaining: Double? = nil, age: Double = 0, status: String = "scheduled", type: String = "regular") -> ResetAlarmEvent? {
            let checked = now.addingTimeInterval(-age)
            let ref = ResetRadarSources.Primary.Source(url: nil)
            let watch = percent.map { ResetRadarSources.Primary.Watch(reset_chance_percent: $0,
                forecast_window: "24h", observed_at: iso.string(from: checked.addingTimeInterval(-10)),
                expires_at: iso.string(from: now.addingTimeInterval(3600)), text: "test", source: ref) }
            let planned = remaining.map { ResetRadarSources.Primary.Scheduled(id: "test", status: status,
                scheduled_for: iso.string(from: now.addingTimeInterval($0)), announced_at: iso.string(from: checked.addingTimeInterval(-120)),
                reset_type: type, text: "test", source: ref) }
            let primary = ResetRadarSources.Primary(data: .init(latest_reset: nil, scheduled_reset: planned, active_watch: watch),
                meta: .init(generated_at: iso.string(from: checked)))
            return ResetAlarmEvent.current(.init(primary: primary, checkedAt: checked, errors: []), now: now)
        }
        expect(event(percent: nil) == nil && event(percent: 80) == nil, "empty or exactly 80")
        expect(event(percent: 80.1)?.headline.contains("80.1%") == true && event(percent: 93, age: 1800) == nil, "strict threshold and freshness")
        expect(event(percent: 93, remaining: 1500)?.headline.contains("%") == false, "do not label an unrelated schedule with a rolling forecast")
        expect(event(percent: nil, remaining: 40, status: "cancelled") == nil, "withdrawal")
        expect(event(percent: nil, remaining: 60, type: "banked") == nil, "no unrelated reward alarm")
        expect(event(percent: nil, remaining: -1) == nil, "expired announcement")
        guard let early = event(percent: nil, remaining: 1500),
              let late = event(percent: 60, remaining: 570) else { failures.append("missing timed alarm"); return }
        expect(early.phoneTime(now: now) == now.addingTimeInterval(900), "iCloud advance")
        expect(history.takeAlarm(early, now: now), "first sighting without probability")
        expect(!ResetAlarmHistory(prefs).takeAlarm(early, now: now), "relaunch")
        expect(history.takeAlarm(early, now: now.addingTimeInterval(900)), "ten minutes")
        expect(!history.takeAlarm(early, now: now.addingTimeInterval(920)), "no repeat at next tick")
        expect(history.takeAlarm(late, now: now) && !history.takeAlarm(late, now: now.addingTimeInterval(40)), "late detection once")
        expect(history.take("mail-" + early.key, now: now) && !history.take("mail-" + early.key, now: now), "mail only once")
        expect(history.take("phone-" + early.key, now: now), "delivery channels independent")
    }
}
