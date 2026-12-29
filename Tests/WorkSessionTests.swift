import Foundation
import CoreGraphics

var failures: [String] = []
func check(_ condition: Bool, _ message: String) { if !condition { failures.append(message) } }

// ── 专注倒计时状态机（WorkSession） ─────────────────────────────────────
// 45 分钟工作 → 5 分钟休息，休息结束自动进入下一轮。

let t0 = Date(timeIntervalSince1970: 1_800_000_000)
let settings = WorkSessionSettings.default

// 1. 空闲态展示完整的 45 分钟
var engine = WorkSessionEngine()
check(engine.state.phase == .idle, "starts idle")
check(engine.state.remaining(now: t0, settings: engine.settings) == 45 * 60, "idle shows the full work duration")
check(engine.state.remainingText(now: t0, settings: engine.settings) == "45:00", "idle text is 45:00")
check(engine.tick(now: t0).isEmpty, "idle never fires")

// 2. 开始专注
check(engine.start(now: t0) == [.started], "start emits one event")
check(engine.state.phase == .working && engine.state.deadline == t0.addingTimeInterval(45 * 60), "work deadline is 45 minutes out")
check(engine.start(now: t0.addingTimeInterval(1)).isEmpty, "start is idempotent while working")
check(engine.state.remainingText(now: t0.addingTimeInterval(60), settings: engine.settings) == "44:00", "countdown follows the clock")

// 3. 未到点不响
check(engine.tick(now: t0.addingTimeInterval(45 * 60 - 1)).isEmpty, "one second early is still work time")
check(engine.state.phase == .working, "still working before the deadline")

// 4. 到点响铃并进入休息
let finish = engine.tick(now: t0.addingTimeInterval(45 * 60))
check(finish == [.workFinished(overdue: 0)], "deadline fires exactly one workFinished event")
check(engine.state.phase == .resting && engine.state.completedRounds == 1, "work end starts a break and counts the round")
check(engine.state.deadline == t0.addingTimeInterval(45 * 60 + 5 * 60), "break runs five minutes from the moment it starts")
check(engine.state.remainingText(now: t0.addingTimeInterval(45 * 60), settings: engine.settings) == "05:00", "break shows 05:00")

// 5. 休息结束自动进入下一轮
let breakEnd = engine.tick(now: t0.addingTimeInterval(50 * 60))
check(breakEnd == [.breakFinished(overdue: 0)], "break end emits one event")
check(engine.state.phase == .working && engine.state.completedRounds == 1, "break end starts the next round")
check(engine.state.deadline == t0.addingTimeInterval(50 * 60 + 45 * 60), "next round is another full 45 minutes")

// 6. 睡眠 / 迟到：事件带上迟到时长，由上层决定是否响铃
var sleepy = WorkSessionEngine()
_ = sleepy.start(now: t0)
let late = sleepy.tick(now: t0.addingTimeInterval(45 * 60 + 200))
check(late == [.workFinished(overdue: 200)], "late wake reports how late it is")
check(sleepy.state.deadline == t0.addingTimeInterval(45 * 60 + 200 + 5 * 60), "a late break still starts from now, not from the missed deadline")
check(200 > WorkSessionState.quietOverdue, "two hundred seconds counts as quiet for the caller")

// 7. 暂停与继续
var paused = WorkSessionEngine()
_ = paused.start(now: t0)
_ = paused.pause(now: t0.addingTimeInterval(600))
check(paused.state.isPaused && paused.state.deadline == nil, "pause clears the deadline")
check(paused.state.remainingText(now: t0.addingTimeInterval(3600), settings: paused.settings) == "35:00", "paused time does not count down")
check(paused.tick(now: t0.addingTimeInterval(7200)).isEmpty, "paused engine never fires")
check(paused.resume(now: t0.addingTimeInterval(7200)) == [.resumed], "resume emits one event")
check(paused.state.deadline == t0.addingTimeInterval(7200 + 35 * 60), "resume rebuilds the deadline from the remaining time")
check(paused.pause(now: t0.addingTimeInterval(7200)).isEmpty == false, "can pause again")

// 8. 跳过休息
var skipping = WorkSessionEngine()
_ = skipping.start(now: t0)
_ = skipping.tick(now: t0.addingTimeInterval(45 * 60))
check(skipping.skipBreak(now: t0.addingTimeInterval(45 * 60 + 30)) == [.skippedBreak], "skip ends the break early")
check(skipping.state.phase == .working && skipping.state.deadline == t0.addingTimeInterval(45 * 60 + 30 + 45 * 60), "skip starts a full work round")
check(skipping.skipBreak(now: t0).isEmpty, "skip is only valid during a break")

// 9. 推迟：每轮休息一次，每次 5 分钟
var postponing = WorkSessionEngine()
_ = postponing.start(now: t0)
_ = postponing.tick(now: t0.addingTimeInterval(45 * 60))
let postpone = postponing.postponeBreak(now: t0.addingTimeInterval(45 * 60))
check(postpone == [.postponed(seconds: 300)], "postpone defers the reminder for five minutes")
check(postponing.state.isDeferred && postponing.state.deadline == t0.addingTimeInterval(50 * 60), "dismiss and remind in five minutes")
check(postponing.state.postponesUsed == 1, "postpone is recorded")
check(postponing.postponeBreak(now: t0.addingTimeInterval(45 * 60)).isEmpty, "only one postpone per break")
check(postponing.tick(now: t0.addingTimeInterval(50 * 60 - 1)).isEmpty, "no early reminder")
let due = t0.addingTimeInterval(50 * 60)
check(postponing.tick(now: due) == [.workFinished(overdue: 0)], "the reminder returns")
check(postponing.state.completedRounds == 1 && postponing.state.phase == .resting, "postpone is not a second round")
check(postponing.state.remainingText(now: due, settings: settings) == "05:00", "full break after postponement")
check(postponing.postponeBreak(now: due).isEmpty, "second reminder cannot be postponed again")
_ = postponing.tick(now: t0.addingTimeInterval(55 * 60))
check(postponing.state.phase == .working && postponing.state.postponesUsed == 0, "the next break can be postponed again")

// 10. 重置保留已完成轮数
var resetting = WorkSessionEngine()
_ = resetting.start(now: t0)
_ = resetting.tick(now: t0.addingTimeInterval(45 * 60))
check(resetting.reset() == [.reset], "reset emits one event")
check(resetting.state.phase == .idle && resetting.state.completedRounds == 1, "reset clears the timer but keeps the round count")
check(resetting.state.deadline == nil && !resetting.state.isPaused, "reset leaves a clean state")
check(resetting.reset().isEmpty, "reset is a no-op when idle")

// 11. 改时长：运行中的一轮不被截断
var editing = WorkSessionEngine()
_ = editing.start(now: t0)
check(editing.updateSettings(WorkSessionSettings(workMinutes: 25, breakMinutes: 10)).isEmpty, "changing settings never fires events")
check(editing.settings.workMinutes == 25, "new settings apply immediately to the next round")
check(editing.state.deadline == t0.addingTimeInterval(45 * 60), "the running round keeps its original length")
_ = editing.tick(now: t0.addingTimeInterval(45 * 60))
check(editing.state.deadline == t0.addingTimeInterval(45 * 60 + 10 * 60), "the next break uses the new break length")
_ = editing.tick(now: t0.addingTimeInterval(55 * 60))
check(editing.state.deadline == t0.addingTimeInterval(55 * 60 + 25 * 60), "the next work round uses the new work length")

// 12. 时长夹取
check(WorkSessionSettings(workMinutes: 0, breakMinutes: 0).normalized() == WorkSessionSettings(workMinutes: 5, breakMinutes: 1),
      "zero durations clamp to the minimum")
check(WorkSessionSettings(workMinutes: 9999, breakMinutes: 9999).normalized() == WorkSessionSettings(workMinutes: 180, breakMinutes: 60),
      "absurd durations clamp to the maximum")
check(WorkSessionSettings.workChoices.contains(45) && WorkSessionSettings.breakChoices.contains(5), "menu offers 45 / 5")

// 13. 倒计时文本
check(WorkSessionClock.text(0) == "00:00", "zero renders as 00:00")
check(WorkSessionClock.text(59.2) == "01:00", "partial seconds round up")
check(WorkSessionClock.text(2700) == "45:00", "45 minutes renders as 45:00")
check(WorkSessionClock.text(3600) == "1:00:00", "an hour switches to H:MM:SS")
check(WorkSessionClock.text(-5) == "00:00", "negative time clamps to zero")

// 14. 进度
var progress = WorkSessionEngine()
_ = progress.start(now: t0)
check(abs(progress.state.progress(now: t0, settings: progress.settings)) < 0.0001, "progress starts at zero")
check(abs(progress.state.progress(now: t0.addingTimeInterval(45 * 60 / 2), settings: progress.settings) - 0.5) < 0.0001,
      "progress is half way at half time")

// 15. 持久化：重启后接着上一轮
let suite = "WorkSessionTests"
UserDefaults.standard.removePersistentDomain(forName: suite)
let defaults = UserDefaults(suiteName: suite)!

var saved = WorkSessionEngine(settings: WorkSessionSettings(workMinutes: 60, breakMinutes: 10))
_ = saved.start(now: t0)
WorkSessionPersistence.save(
    WorkSessionPersistence.Snapshot(
        phase: saved.state.phase,
        deadline: saved.state.deadline,
        isPaused: saved.state.isPaused,
        pausedRemaining: saved.state.pausedRemaining,
        completedRounds: saved.state.completedRounds,
        postponesUsed: saved.state.postponesUsed,
        workMinutes: saved.settings.workMinutes,
        breakMinutes: saved.settings.breakMinutes
    ),
    defaults: defaults
)
let restored = WorkSessionPersistence.load(defaults: defaults, now: t0.addingTimeInterval(600))
check(restored?.phase == .working, "an in-flight session survives a restart")
check(restored?.settings == WorkSessionSettings(workMinutes: 60, breakMinutes: 10), "settings survive a restart")
check(restored?.deadline == t0.addingTimeInterval(60 * 60), "the deadline is absolute, so the remaining time stays correct")

// 16. 持久化：到点已久的一轮作废，不会一启动就响
let stale = WorkSessionPersistence.load(defaults: defaults, now: t0.addingTimeInterval(60 * 60 + 600))
check(stale?.phase == .idle && stale?.deadline == nil, "a long-past deadline resets instead of ringing at launch")

// 17. 持久化：暂停态跨重启保留
var pausedSave = WorkSessionEngine()
_ = pausedSave.start(now: t0)
_ = pausedSave.pause(now: t0.addingTimeInterval(300))
WorkSessionPersistence.save(
    WorkSessionPersistence.Snapshot(
        phase: pausedSave.state.phase, deadline: nil, isPaused: true,
        pausedRemaining: pausedSave.state.pausedRemaining, completedRounds: 0,
        postponesUsed: 0, workMinutes: 45, breakMinutes: 5
    ),
    defaults: defaults
)
let pausedLoad = WorkSessionPersistence.load(defaults: defaults, now: t0.addingTimeInterval(86400))
check(pausedLoad?.isPaused == true && pausedLoad?.pausedRemaining == 40 * 60, "a paused session survives a restart with its remaining time")

// 18. 读坏的偏好不会变成 0 秒
defaults.set(try! JSONEncoder().encode(WorkSessionPersistence.Snapshot(
    phase: .working, deadline: t0.addingTimeInterval(3600), isPaused: false, pausedRemaining: 0,
    completedRounds: 0, postponesUsed: 0, workMinutes: 0, breakMinutes: 0
)), forKey: WorkSessionPersistence.snapshotKey)
let clamped = WorkSessionPersistence.load(defaults: defaults, now: t0)
check(clamped?.settings == WorkSessionSettings(workMinutes: 5, breakMinutes: 1), "corrupt durations are clamped on load")

UserDefaults.standard.removePersistentDomain(forName: suite)

// 19. 校园铃声：下课铃与上课铃都是现场合成的合法 WAV，长度不同、不削顶
let classOver = SchoolBell.data(for: .classOver)
let classStart = SchoolBell.data(for: .classStart)
check(classOver.count > 44 && classOver.prefix(4) == Data("RIFF".utf8), "class-over bell is a RIFF file")
check(classOver.prefix(12).suffix(4) == Data("WAVE".utf8), "class-over bell declares WAVE")
check(classOver.prefix(40).suffix(4) == Data("data".utf8), "wav header declares the data chunk at byte 36")
check(classStart.count > classOver.count, "class-start bell rings longer than class-over")
check(classOver.count == 44 + Int(SchoolBell.Kind.classOver.duration * SchoolBell.sampleRate) * 2,
      "class-over matches its declared duration at 16-bit mono")
check(classStart.count == 44 + Int(SchoolBell.Kind.classStart.duration * SchoolBell.sampleRate) * 2,
      "class-start matches its declared duration at 16-bit mono")

func peak(_ data: Data) -> Int {
    let bytes = [UInt8](data)
    var maximum = 0
    var index = 44
    while index + 1 < bytes.count {
        let raw = UInt16(bytes[index]) | (UInt16(bytes[index + 1]) << 8)
        maximum = max(maximum, abs(Int(Int16(bitPattern: raw))))
        index += 2
    }
    return maximum
}
check(peak(classOver) > 8_000 && peak(classOver) < 32_000, "class-over is audible without clipping")
check(peak(classStart) > 8_000 && peak(classStart) < 32_000, "class-start is audible without clipping")

// 20. 休息标语：四种风格随机抽，不重复上一句
struct SeededGenerator: RandomNumberGenerator {
    var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func next() -> UInt64 {
        state = state &* 6364136223846793005 &+ 1442695040888963407
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }
}

check(BreakSloganStyle.allCases.count == 4, "four slogan styles")
for style in BreakSloganStyle.allCases {
    check(BreakSloganBook.all(style).count >= 8, "style \(style.rawValue) has enough lines")
}
let allLines = BreakSloganStyle.allCases.flatMap { BreakSloganBook.all($0) }
check(Set(allLines).count == allLines.count, "no duplicated slogan text")
check(allLines.count == BreakSloganBook.totalCount, "total count matches the book")

var generator = SeededGenerator(seed: 42)
let noon = Calendar.current.date(from: DateComponents(year: 2026, month: 11, day: 3, hour: 10))!
let lateNight = Calendar.current.date(from: DateComponents(year: 2026, month: 11, day: 3, hour: 23))!

var avoidedViolations = 0
var seen = Set<String>()
for _ in 0..<200 {
    let picked = BreakSloganBook.pick(now: noon, avoiding: "屏幕不会跑，命会。", using: &generator)
    if picked.text == "屏幕不会跑，命会。" { avoidedViolations += 1 }
    if !BreakSloganBook.all(picked.style).contains(picked.text) { avoidedViolations += 1 }
    seen.insert(picked.text)
}
check(avoidedViolations == 0, "a reroll never repeats the avoided line and always comes from its style")
check(seen.count > 10, "random picks cover more than a handful of lines")

func styleShare(at date: Date, seed: UInt64) -> [BreakSloganStyle: Double] {
    var generator = SeededGenerator(seed: seed)
    var counts: [BreakSloganStyle: Int] = [:]
    for _ in 0..<2_000 {
        let picked = BreakSloganBook.pick(now: date, avoiding: nil, using: &generator)
        counts[picked.style, default: 0] += 1
    }
    return counts.mapValues { Double($0) / 2_000 }
}

let nightShare = styleShare(at: lateNight, seed: 7)
check((nightShare[.gentle] ?? 0) + (nightShare[.zen] ?? 0) > 0.55, "late night leans gentle and zen")
let dayShare = styleShare(at: noon, seed: 7)
check((dayShare[.sharp] ?? 0) > 0.25, "daytime leans sharp")
check(abs(dayShare.values.reduce(0, +) - 1) < 0.001, "weights always pick exactly one style")

// 同一时间轴应能在 14 秒预览和真实休息间切换，停舞期间不循环刷新。
let quiet = FishBreakTiming(elapsed: 150, remaining: 150)
check(quiet.quiet && quiet.pose == 10, "steady rest pose")
check(FishBreakTiming(elapsed: 298, remaining: 2).pose == 12, "wave before returning")
check(FishBreakTiming(elapsed: 300, remaining: 0).pose == 14, "exit ends at deadline")
for frame in 0...420 {
    let t = Double(frame) / 30
    check(abs(FishBreakTiming(elapsed: t, remaining: 14 - t).pose - t) < 0.0001, "preview timeline")
}
var deferred = WorkSessionEngine(settings: WorkSessionSettings(workMinutes: 25, breakMinutes: 10))
_ = deferred.start(now: t0)
_ = deferred.tick(now: t0.addingTimeInterval(1500))
_ = deferred.postponeBreak(now: t0.addingTimeInterval(1530))
check(deferred.state.deadline == t0.addingTimeInterval(1830), "five minutes from the actual click")
_ = deferred.pause(now: t0.addingTimeInterval(1540))
_ = deferred.resume(now: t0.addingTimeInterval(1600))
_ = deferred.tick(now: t0.addingTimeInterval(1890))
check(deferred.state.deadline == t0.addingTimeInterval(2490), "full custom break after deferred pause")
check(deferred.state.completedRounds == 1, "custom round counted once")
let desktop = CGRect(x: 0, y: 0, width: 2560, height: 1440)
let toolbar = CGRect(x: 0, y: 0, width: 2560, height: 115)
check(RestPresentation.shouldWait(app: "com.google.Chrome", target: desktop, windows: [desktop]), "fullscreen playback defers")
check(!RestPresentation.shouldWait(app: "com.google.Chrome", target: desktop, windows: [toolbar, desktop]), "visible Chrome toolbar allows work reminder")
check(RestPresentation.shouldWait(app: "com.apple.iWork.Keynote", target: desktop, windows: [desktop]), "slideshow defers")
check(!RestPresentation.shouldWait(app: nil, target: desktop, windows: [desktop.offsetBy(dx: 2560, dy: 0)]), "other display is independent")
// 来源、检索、无重复和断点恢复。预览与换题分开核对。
let tips = BreakKnowledge.bundled
check(tips.count >= 42 && tips.allSatisfy(\.usable), "all bundled facts are readable and sourced")
check(tips.filter(\.surprising).count >= 20, "surprising topics")
check(Set(tips.map(\.id)).count == tips.count, "unique lesson IDs")
check(tips.contains { $0.matches("蛋白质 鸡蛋") }, "search multiple words")
check(tips.contains { $0.matches("青菜") && $0.detail.contains("300") }, "vegetables")
check(tips.contains { $0.matches("反常识 钠") }, "counterintuitive fact")
let deckDefaults = UserDefaults(suiteName: "fish-unit." + UUID().uuidString)!
let study = BreakDeck(defaults: deckDefaults)
let sample = BreakDeck()
var ids = Set<String>()
var previous = ""
for round in 1...max(1, tips.count) {
    let chosen = study.pick(from: tips, round: round)
    check(ids.insert(chosen.id).inserted, "no duplicates before exhaustion")
    check(study.pick(from: tips, round: round) == chosen, "same after deferral")
    _ = sample.pick(from: tips, round: 0, next: true)
    check(BreakDeck(defaults: deckDefaults).pick(from: tips, round: round) == chosen, "same after restart and preview")
    previous = chosen.id
}
let newTip = study.pick(from: tips, round: tips.count + 1)
check(newTip.id != previous, "no repeat at cycle boundary")
let changed = study.pick(from: tips, round: tips.count + 1, next: true)
check(changed.id != newTip.id && study.pick(from: tips, round: tips.count+1) == changed, "manual choice sticks")
check(study.pick(from: [], round: 0) == .fallback, "missing data is safe")
deckDefaults.removeObject(forKey:"energy-rest-knowledge-v1")
if let tip = tips.first {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try! FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let url = directory.appendingPathComponent("local.json")
    let extra = BreakTip(id: "new", topic: "营养", surprising: false, title: "测试增补", detail: tip.detail,
                         explanation: tip.explanation, reviewed: tip.reviewed, sources: tip.sources)
    try! JSONEncoder().encode([tip, extra, extra, BreakTip.fallback]).write(to: url)
    check(BreakKnowledge.load(extra: url) == tips + [extra], "local additions validated and deduplicated")
    try! Data("bad data".utf8).write(to: url)
    check(BreakKnowledge.load(extra: url) == tips, "bad extra does not block bundled lessons")
}
check(!allLines.contains { $0.contains("效率回来 50%") || $0.contains("腰椎压力翻倍") }, "no unsupported claims")
if failures.isEmpty {
    print("WorkSessionTests: PASS")
    exit(0)
}
print("WorkSessionTests: \(failures.count) FAILED")
for failure in failures { print("  ✗ \(failure)") }
exit(1)
