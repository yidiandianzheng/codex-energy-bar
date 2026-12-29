import AppKit

/// 独立进程、独立偏好、无音频。推进真实专注控制器，检查实际创建的窗口。
@main
enum FishBreakPresentationTests {
    @MainActor static func main() {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        let suite = "ring.break.check." + UUID().uuidString
        let prefs = UserDefaults(suiteName: suite)!
        let reduced = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        print("系统减少动态效果", reduced, "全屏展示", RestDisplay.isPresenting())
        func closeAnimation(_ window: NSWindow) {
            let button = window.contentView!.subviews.compactMap { $0 as? NSButton }.first { $0.title == "关闭动画" }!
            precondition(window.contentView!.bounds.contains(button.frame))
            button.performClick(nil)
            precondition(!window.isVisible)
        }
        var ok = true
        let approved: Set<BreakDance> = [.sway,.stretch,.hop,.tea,.wing]
        precondition(Set(BreakDanceDeck.enabled) == approved)
        prefs.set(Data(#"{"round":0,"last":"wave","rest":["heart","reach","wing","salute"]}"#.utf8), forKey:"energy-break-dance-v3")
        precondition(BreakDanceDeck(defaults:prefs).pick(round:0) == .wing)
        print("旧版女主缓存及候选队列过滤通过")
        do {
            prefs.removePersistentDomain(forName: suite)
            var previous: BreakDance?
            let count = 5
            for group in 0..<100 {
                var seen = Set<BreakDance>()
                for index in 0..<count {
                    let round = group * count + index
                    let dance = BreakDanceDeck(defaults: prefs).pick(round: round)
                    precondition(dance != previous && (approved.contains(dance)))
                    precondition(BreakDanceDeck(defaults: prefs).pick(round: round) == dance)
                    previous = dance
                    seen.insert(dance)
                }
                precondition(seen.count == count)
            }
            print("轮播及重建验证", count * 100, "轮")
        }
        let start = Date().addingTimeInterval(-45 * 60)
        for (i,setting) in ([true, true, false, nil] as [Bool?]).enumerated() {
            prefs.removePersistentDomain(forName: suite)
            if let setting { prefs.set(setting, forKey: WorkSessionPersistence.fishEnabledKey) }
            if i == 1 {
                prefs.set(Data(#"{"rest":["tea"]}"#.utf8), forKey:"energy-break-dance-v3")
            }
            var presenting = i == 1
            let session = WorkSessionController(defaults: prefs, now: start, isPresenting: { presenting })
            session.start(now: start)
            if i == 0 {
                var titles = Set<String>()
                for _ in 0..<5 {
                    session.previewFishBreak()
                    NSApp.windows.filter { $0.title == "随机预览休息动画" }.forEach { $0.alphaValue = 0 }
                    if let title = session.danceTitle { titles.insert(title) }
                }
                closeAnimation(NSApp.windows.first { $0.isVisible && $0.title == "随机预览休息动画" }!)
                precondition(!session.fishBreakVisible && session.state.phase == .working)
                precondition(titles == Set(BreakDanceDeck.enabled.map(\.title)))
                precondition(prefs.data(forKey: "energy-break-dance-v3") == nil)
                print("独立预览", titles)
            }
            let due = start.addingTimeInterval(45 * 60)
            session.tick(now: due.addingTimeInterval(-1))
            if session.state.phase != .working { ok = false }
            session.tick(now: due)
            if presenting {
                if session.state.phase != .working || session.fishBreakVisible { ok = false }
                presenting = false
                session.tick(now: due.addingTimeInterval(1))
                print("全屏展示退出后检查补弹")
            }
            let windows = NSApp.windows.filter { $0.isVisible && ["陪你休息","该休息了"].contains($0.title) }
            let expected = (setting ?? !reduced) ? "陪你休息" : "该休息了"
            let actual = windows.map(\.title)
            windows.forEach { $0.alphaValue = 0 }
            print("开关",setting as Any,"到点",session.state.phase.rawValue,"预期",expected,"实测",actual)
            if session.state.phase != .resting || actual != [expected] { ok = false }
            if i == 1, let view = windows.first?.contentView, let dir = ProcessInfo.processInfo.environment["FISH_TEST_FRAMES"] {
                var frames = [Data]()
                precondition(session.danceTitle == BreakDance.tea.title)
                for delay in [5.6, 2.1, 3.4, 2.2, 2.0] {
                    RunLoop.main.run(until: Date().addingTimeInterval(delay))
                    guard let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { ok = false; break }
                    view.cacheDisplay(in: view.bounds, to: bitmap)
                    guard let png = bitmap.representation(using: .png, properties: [:]) else { ok = false; break }
                    frames.append(png)
                    do { try png.write(to: URL(fileURLWithPath: dir).appendingPathComponent("stage-\(frames.count).png")) }
                    catch { ok = false }
                }
                if frames.count != 5 || Set(frames).count != 5 { ok = false }
                let left = session.state.remaining(now: Date(), settings: session.settings)
                print("真实心跳休息剩余秒", Int(left))
                if !(272...286).contains(left) { ok = false }
            }
            if i == 0 {
                let title = session.danceTitle
                session.postponeBreak(now: due.addingTimeInterval(7))
                session.tick(now: due.addingTimeInterval(307))
                NSApp.windows.filter { $0.title == "陪你休息" }.forEach { $0.alphaValue = 0 }
                precondition(title != nil && title == session.danceTitle && session.state.completedRounds == 1)
                print("推迟后保留", title!)
            }
            if i == 1 {
                let end = session.state.deadline!
                closeAnimation(windows[0])
                session.tick(now: due.addingTimeInterval(18))
                precondition(session.state.phase == .resting && session.state.deadline == end)
                session.pause(now: due.addingTimeInterval(19))
                session.resume(now: due.addingTimeInterval(20))
                session.tick(now: due.addingTimeInterval(21))
                precondition(!session.fishBreakVisible && !NSApp.windows.contains { $0.isVisible && $0.title == "该休息了" })
                session.tick(now: session.state.deadline!)
                precondition(session.state.phase == .working)
                session.tick(now: session.state.deadline!)
                precondition(session.fishBreakVisible && session.state.phase == .resting)
                print("关闭、心跳、暂停恢复、下轮重现通过")
                session.skipBreak(now: session.state.deadline!.addingTimeInterval(-10))
                session.shutdown()
                continue
            }
            session.skipBreak(now: due.addingTimeInterval(i == 0 ? 308 : 7))
            if session.state.phase != .working || windows.contains(where: { $0.isVisible }) { ok = false }
            session.shutdown()
        }
        prefs.removePersistentDomain(forName: suite)
        print(ok ? "PASS" : "FAIL")
        exit(ok ? 0 : 1)
    }
}
