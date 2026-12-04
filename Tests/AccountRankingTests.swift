import Foundation

var failures: [String] = []
func check(_ condition: Bool, _ message: String) { if !condition { failures.append(message) } }

// ── 账户网格双排名排序（AccountRanking） ──────────────────────────────────

let suite = "AccountRankingTests"
UserDefaults.standard.removePersistentDomain(forName: suite)

func freshTracker() -> AccountUsageTracker {
    AccountUsageTracker(defaults: UserDefaults(suiteName: suite)!)
}

let now = Date(timeIntervalSince1970: 1_800_000_000)
let ids = ["codex", "deepseek", "doubao", "workbuddy", "workbuddyintl", "dumate", "qwenwork", "qoder", "trae"]

// 未置顶的豆包始终排在其他编程账户后，高频访问也不改变其他账户排序。
let idle = AccountRankingEngine(tracker: freshTracker()).orderedIDs(ids, now: now)
check(idle == ["codex", "deepseek", "workbuddy", "workbuddyintl", "qwenwork", "qoder", "trae", "dumate", "doubao"],
      "zero usage: default order, got \(idle)")
let heavyTracker = freshTracker()
for _ in 0..<20 { heavyTracker.recordOpen(id: "doubao", now: now) }
check(AccountRankingEngine(tracker: heavyTracker).orderedIDs(ids, now: now) == idle,
      "Doubao usage must not change other accounts' relative ranking")

// 4. Codex 固定第一；手动置顶决定其余账户的顺序
let pinSuite = "AccountRankingPinTests"
UserDefaults.standard.removePersistentDomain(forName: suite)
let pins = AccountPinStore(defaults: UserDefaults(suiteName: pinSuite)!)
pins.toggle("trae")
pins.toggle("doubao")
let pinned = AccountRankingEngine(tracker: freshTracker(), pinnedIDs: pins.orderedIDs).orderedIDs(ids, now: now)
check(pinned.first == "codex", "pin: codex stays first, got \(pinned.first ?? "nil")")
check(pinned.count > 2 && pinned[1] == "doubao", "pin: last pinned (豆包) sorts first after codex")
check(pinned[2] == "trae", "pin: earlier pinned (trae) third")
pins.toggle("doubao")
let unpinned = AccountRankingEngine(tracker: freshTracker(), pinnedIDs: pins.orderedIDs).orderedIDs(ids, now: now)
check(unpinned.first == "codex" && unpinned[1] == "trae",
      "unpin: codex first, trae still pinned second, got \(unpinned.prefix(2))")
pins.toggle("trae")
let cleared = AccountRankingEngine(tracker: freshTracker(), pinnedIDs: pins.orderedIDs).orderedIDs(ids, now: now)
check(cleared.first == "codex", "unpin: clearing all pins keeps codex first, got \(cleared.first ?? "nil")")

// 同分的普通账户仍保持输入顺序。
check(AccountRankingEngine(tracker: freshTracker()).orderedIDs(["b", "a"], now: now) == ["b", "a"],
      "stable: tie keeps original order")

// 6. 衰减：3 天前的一次打开 ≈ 今天 0.5 次；10 天后只剩 ~0.1
let decayTracker = freshTracker()
decayTracker.recordOpen(id: "deepseek", now: now.addingTimeInterval(-3 * 86_400))
let half = decayTracker.decayedScore(id: "deepseek", now: now)
check(abs(half - 0.5) < 0.01, "decay: one open 3 days ago scores 0.5, got \(half)")
decayTracker.recordOpen(id: "deepseek", now: now.addingTimeInterval(-10 * 86_400))
let far = decayTracker.decayedScore(id: "deepseek", now: now)
check(far < 0.65 && far > 0.5, "decay: 10-day-old open adds only ~0.1, got \(far)")

// 7. 窗口裁剪：14 天前的事件被丢弃
let windowTracker = freshTracker()
windowTracker.recordOpen(id: "qwenwork", now: now.addingTimeInterval(-20 * 86_400))
check(windowTracker.decayedScore(id: "qwenwork", now: now) == 0, "window: events older than 14 days are dropped")

// 8. 每账户 500 条上限
let capTracker = freshTracker()
for _ in 0..<600 { capTracker.recordOpen(id: "codex", now: now) }
let capped = capTracker.decayedScore(id: "codex", now: now)
check(abs(capped - 500) < 0.01, "cap: at most 500 events counted, got \(capped)")

// 9. 单元素与空列表不崩
check(AccountRankingEngine(tracker: freshTracker()).orderedIDs(["codex"], now: now) == ["codex"], "single id passthrough")
check(AccountRankingEngine(tracker: freshTracker()).orderedIDs([], now: now).isEmpty, "empty list passthrough")

// 10. reset 清空后回到能力排序
let resetTracker = freshTracker()
for _ in 0..<10 { resetTracker.recordOpen(id: "doubao", now: now) }
resetTracker.reset()
check(AccountRankingEngine(tracker: resetTracker).orderedIDs(ids, now: now).first == "codex", "reset: usage log cleared, capability order restored")

UserDefaults.standard.removePersistentDomain(forName: suite)
UserDefaults.standard.removePersistentDomain(forName: pinSuite)

if failures.isEmpty {
    print("Account ranking tests passed")
} else {
    print(failures.joined(separator: "\n"))
    exit(1)
}
