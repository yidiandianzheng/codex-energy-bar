import Foundation

var failures: [String] = []
func expect(_ condition: @autoclosure () -> Bool, _ message: String) {
    if !condition() { failures.append(message) }
}
let origin = Date(timeIntervalSince1970: 1_800_000_000)
func date(_ seconds: Double) -> Date { origin.addingTimeInterval(seconds) }

func reading(_ time: Double, start: Double = 0, end: Double = 1000,
             percent: Int? = 10, identity: String? = "safe-account-hash-a",
             state: BalanceState = .ok, provider: BalanceProvider = .grokbot) -> BalanceReading {
    var result = BalanceReading(id: provider.id, title: provider.title, systemImage: provider.systemImage,
                                valueText: percent.map(String.init), unitPrefix: nil, unitSuffix: "%",
                                caption: nil, detail: nil, percent: percent, windows: [], state: state,
                                sourceURL: nil, updatedAt: date(time))
    result.sourceIdentity = identity
    result.billingCycleStart = date(start)
    result.billingCycleEnd = date(end)
    return result
}

let suite = "ComputeRing.GrokResetTests.\(UUID().uuidString)"
let defaults = UserDefaults(suiteName: suite)!
defer { defaults.removePersistentDomain(forName: suite) }
func tracker(_ key: String) -> GrokResetTracker { GrokResetTracker(defaults: defaults, key: key) }
@discardableResult
func observe(_ tracker: GrokResetTracker, _ sample: BalanceReading) -> String? {
    tracker.observe(sample, now: sample.updatedAt ?? origin)
}

let cycle = tracker("cycle")
expect(observe(cycle, reading(900)) == nil, "first sample establishes a baseline")
expect(observe(cycle, reading(1100, start: 1000, end: 2000, percent: 95)) == "已观测到周期重置", "expired cycle plus a new cycle and quota rise confirms observed reset")
let persisted = defaults.data(forKey: "cycle")
expect(observe(cycle, reading(1100, start: 1000, end: 2000, percent: 100)) == nil, "duplicate timestamps cannot change status")
expect(observe(cycle, reading(1050, start: 1000, end: 2000, percent: 100)) == nil, "out-of-order timestamps are ignored")
expect(defaults.data(forKey: "cycle") == persisted, "rejected observations cannot overwrite persisted state")
let restarted = tracker("cycle")
expect(observe(restarted, reading(1200, start: 1000, end: 2000, percent: 90)) == "已观测到周期重置", "a later same-cycle sample preserves observed reset after restart")

let updated = tracker("update")
observe(updated, reading(900, percent: 80))
expect(observe(updated, reading(1100, start: 1000, end: 2000, percent: 70)) == "已观测到周期更新", "new cycle without a rise confirms update only")

let early = tracker("early")
observe(early, reading(500))
expect(observe(early, reading(600, start: 100, end: 2000, percent: 90)) == nil, "schedule changes before previous expiry cannot confirm a reset")
expect(observe(early, reading(700, start: 200, end: 3000, percent: 95)) == nil, "future cycle changes cannot confirm a reset")

let failed = tracker("failed")
observe(failed, reading(900))
let beforeFailure = defaults.data(forKey: "failed")
expect(observe(failed, reading(1100, start: 1000, end: 2000, percent: 95, state: .failed("test"))) == nil, "failure is ignored")
expect(defaults.data(forKey: "failed") == beforeFailure, "failure does not advance the baseline")
expect(observe(failed, reading(1200, start: 1000, end: 2000, percent: 95)) == "已观测到周期重置", "later success still compares with the last success")

let accounts = tracker("accounts")
observe(accounts, reading(900))
expect(observe(accounts, reading(1100, start: 1000, end: 2000, percent: 95, identity: "safe-account-hash-b")) == nil, "account changes establish a baseline instead of inferring reset")
expect(observe(accounts, reading(1200, start: 1000, end: 2000, percent: 95)) == nil, "switching back cannot reuse a baseline from another account")

let rebound = tracker("rebound")
observe(rebound, reading(500))
expect(observe(rebound, reading(600, percent: 40)) == "检测到额度回升，原因待确认", "same-cycle quota increase never confirms an extra reset")
expect(observe(rebound, reading(700, percent: 40)) == "检测到额度回升，原因待确认", "same-cycle observation preserves the recent uncertain status")

let invalid = tracker("invalid")
expect(observe(invalid, reading(900, identity: nil)) == nil, "identity is required")
expect(defaults.data(forKey: "invalid") == nil, "missing identity leaves no baseline")
expect(observe(invalid, reading(900, provider: .deepseek)) == nil, "other providers are ignored")
expect(invalid.observe(reading(900), now: date(1901)) == nil, "stale data cannot establish a baseline")
var noPeriod = reading(900)
noPeriod.billingCycleEnd = nil
expect(observe(invalid, noPeriod) == nil, "missing cycle end cannot establish reliable continuity")
expect(observe(invalid, reading(900, start: 1000, end: 900)) == nil, "reversed cycle timestamps are rejected")
expect(defaults.data(forKey: "invalid") == nil, "invalid samples leave persisted state untouched")

let unchanged = tracker("unchanged")
observe(unchanged, reading(900))
expect(observe(unchanged, reading(1100)) == nil, "time passing alone does not confirm reset")
expect(observe(unchanged, reading(1200)) == nil, "unchanged expired readings continue to await confirmation")

let regress = tracker("regress")
observe(regress, reading(1200, start: 1000, end: 2000))
let beforeRegression = defaults.data(forKey: "regress")
expect(observe(regress, reading(1300, start: 0, end: 1000, percent: 100)) == nil, "cycle metadata regression is ignored")
expect(defaults.data(forKey: "regress") == beforeRegression, "regressed cycle cannot replace a baseline")

let unknown = tracker("unknown")
observe(unknown, reading(900, percent: nil))
expect(observe(unknown, reading(1100, start: 1000, end: 2000, percent: 95)) == "已观测到周期更新", "unknown prior quota cannot establish a quota rise")

let endOnly = tracker("end-only")
var firstEnd = reading(900)
firstEnd.billingCycleStart = nil
expect(observe(endOnly, firstEnd) == nil, "an end-only sample can establish a baseline without inventing a start")
var nextEnd = reading(1100, start: 1000, end: 2000, percent: 10)
nextEnd.billingCycleStart = nil
expect(observe(endOnly, nextEnd) == "已观测到周期更新", "advanced end after expiry confirms cycle update without a supplied start")
let endOnlyReload = tracker("end-only")
nextEnd.updatedAt = date(1200)
expect(observe(endOnlyReload, nextEnd) == "已观测到周期更新", "end-only cycle status survives restart")

let endOnlyReset = tracker("end-only-reset")
observe(endOnlyReset, firstEnd)
var resetEnd = reading(1100, start: 1000, end: 2000, percent: 90)
resetEnd.billingCycleStart = nil
expect(observe(endOnlyReset, resetEnd) == "已观测到周期重置", "end-only cycle advance plus quota rise is an observed reset")

let earlyEnd = tracker("early-end")
firstEnd.updatedAt = date(500)
observe(earlyEnd, firstEnd)
nextEnd.updatedAt = date(600)
expect(observe(earlyEnd, nextEnd) == nil, "end-only schedule changes before expiry cannot confirm a reset")

let unchangedStart = tracker("unchanged-start")
observe(unchangedStart, reading(900))
expect(observe(unchangedStart, reading(1100, start: 0, end: 2000, percent: 95)) == nil, "when both starts exist an unchanged start cannot confirm cycle progression")

let expiredConfirmation = tracker("expired-confirmation")
observe(expiredConfirmation, reading(900))
expect(observe(expiredConfirmation, reading(1100, start: 1000, end: 2000, percent: 95)) == "已观测到周期重置", "fixture first confirms the new cycle reset")
expect(observe(expiredConfirmation, reading(2100, start: 1000, end: 2000, percent: 90)) == nil, "an expired unchanged cycle cannot keep the previous reset confirmation")
let expiredConfirmationReload = tracker("expired-confirmation")
expect(observe(expiredConfirmationReload, reading(2200, start: 1000, end: 2000, percent: 90)) == nil, "cleared expired confirmation stays cleared after restart")

let expiredUpdate = tracker("expired-update")
observe(expiredUpdate, reading(900, percent: 90))
expect(observe(expiredUpdate, reading(1100, start: 1000, end: 2000, percent: 80)) == "已观测到周期更新", "fixture first confirms a cycle update")
expect(observe(expiredUpdate, reading(2000, start: 1000, end: 2000, percent: 80)) == nil, "old cycle-update confirmation clears exactly at the next boundary")
expect(observe(expiredUpdate, reading(2100, start: 1000, end: 2000, percent: 90)) == "检测到额度回升，原因待确认", "a rise after an unchanged expired boundary still has an unconfirmed cause")

if failures.isEmpty {
    print("Grok 重置观测测试通过：周期更新、重置、时间与身份隔离、失败、重启及未知边界。")
} else {
    print(failures.joined(separator: "\n"))
    exit(1)
}
