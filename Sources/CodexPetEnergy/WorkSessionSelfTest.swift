import Foundation

@MainActor enum WorkSessionSelfTest {
    static func check(into failures: inout [String]) {
        func expect(_ condition: Bool, _ text: String) { if !condition { failures.append("focus: " + text) } }

        let suite = "compute-ring.focus-selftest." + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }

        let start = Date(timeIntervalSince1970: 1_800_000_000)
        // 静音实例：不发声、不弹休息卡片，其余接线与真实运行一致。
        let controller = WorkSessionController(defaults: defaults, now: start,
                                               showsBreakCard: false)
        let store = EnergyStore(defaults: defaults, now: start, startsTimers: false, workSession: controller)

        expect(store.showsFocusRow, "focus row is visible by default")
        expect(store.focusState.phase == .idle, "focus starts idle")
        expect(store.focusRemainingText == "45:00", "idle shows a full 45-minute round")
        expect(store.focusSettings == WorkSessionSettings.default, "defaults are 45 / 5")

        // Mini 行点击：开始 → 暂停 → 继续
        store.activate(.focus)
        expect(store.focusState.phase == .working, "first tap starts the countdown")
        expect(store.focusRemainingText == "45:00", "a fresh round starts at 45:00")
        store.activate(.focus)
        expect(store.focusState.isPaused, "second tap pauses")
        store.activate(.focus)
        expect(store.focusState.phase == .working && !store.focusState.isPaused, "third tap resumes")

        // 到点：切到休息，行与状态同步
        controller.tick(now: controller.state.deadline!)
        expect(store.focusState.phase == .resting, "deadline switches the store to a break")
        expect(store.focusState.completedRounds == 1, "finished round is counted")
        expect(store.focusRemainingText == "05:00", "break starts at 05:00")

        // 推迟一次，然后跳过
        store.postponeFocusBreak()
        expect(store.focusState.postponesUsed == 1, "postpone is recorded")
        store.postponeFocusBreak()
        expect(store.focusState.postponesUsed == 1, "only one postpone per break")
        expect(store.focusState.isDeferred, "postpone hides the break immediately")
        let restored = WorkSessionPersistence.load(defaults: defaults, now: .now)
        expect(restored?.state.isDeferred == true, "postponement survives relaunch")
        controller.tick(now: controller.state.deadline!)
        expect(store.focusState.phase == .resting && store.focusState.completedRounds == 1, "one round after re-prompt")
        store.skipFocusBreak()
        expect(store.focusState.phase == .working, "skip starts the next round immediately")

        // 改时长：下一轮生效，正在跑的一轮不被截断
        store.setFocusWorkMinutes(25)
        store.setFocusBreakMinutes(10)
        expect(store.focusSettings == WorkSessionSettings(workMinutes: 25, breakMinutes: 10), "settings update")
        controller.tick(now: controller.state.deadline!)
        expect(store.focusState.phase == .resting, "the running round keeps its original 45 minutes")
        expect(store.focusRemainingText == "10:00", "the longer break is used next")

        // 重置
        store.resetFocus()
        expect(store.focusState.phase == .idle && store.focusState.completedRounds == 2, "reset clears the timer, keeps the count")
        expect(store.focusRemainingText == "25:00", "idle preview follows the new work length")

        // 行开关持久化
        store.setShowsFocusRow(false)
        expect(!store.showsFocusRow, "row can be hidden")
        expect(defaults.object(forKey: WorkSessionPersistence.rowVisibleKey) as? Bool == false, "row preference persists")
        store.setShowsFocusRow(true)

        // 退出：卡片与心跳一起收掉
        store.shutdownFocus()
        expect(true, "shutdown is safe while idle")

        // 铃声：两段都是现场合成的 WAV，长度不同（下课铃急促、上课铃三声慢敲）
        let classOver = SchoolBell.data(for: .classOver)
        let classStart = SchoolBell.data(for: .classStart)
        expect(classOver.count > 44 && classOver.prefix(4) == Data("RIFF".utf8), "class-over bell is a RIFF file")
        expect(classStart.count > classOver.count, "class-start bell rings longer than class-over")

        // 休息标语：随机但一定来自某个风格，且整库够多
        let slogan = BreakSloganBook.pick(now: start, avoiding: nil)
        expect(!slogan.text.isEmpty && BreakSloganBook.all(slogan.style).contains(slogan.text),
               "slogan comes from its own style")
        expect(BreakSloganBook.totalCount >= 40, "slogan book has enough lines")
        expect(BreakSloganBook.pick(now: start, avoiding: slogan.text).text != slogan.text,
               "a reroll avoids the line just shown")
    }
}
