import AppKit

/// 只使用本地通知中心、未加入 RunLoop 的 Timer 和假的电源接口。
@main
enum SystemSleepTimerTests {
    @MainActor
    static func main() {
        let center = NotificationCenter()
        var pending: Timer?
        var events: [String] = []
        var slept = 15.0
        var error: String?
        var changes = 0
        func makeTimer() -> SystemSleepTimer {
            SystemSleepTimer(
                notifications: center,
                addTimer: { pending = $0 },
                beginActivity: {
                    events.append("begin")
                    return { events.append("release") }
                },
                requestSleep: { events.append("sleep"); return error },
                sleptSeconds: { slept }
            )
        }

        let transfer = makeTimer()
        let original = Date().addingTimeInterval(731.25)
        transfer.schedule(at: original)
        precondition(transfer.deadline == original && pending?.fireDate == original)
        transfer.schedule(at: Date().addingTimeInterval(-1))
        transfer.schedule(at: Date().addingTimeInterval(90000))
        precondition(transfer.deadline == original)
        transfer.shutdown()
        precondition(transfer.deadline == nil && pending?.isValid == false)
        events.removeAll()
        pending = nil
        let timer = makeTimer()
        timer.onChange = { changes += 1 }
        timer.beforeSleep = {
            precondition(timer.deadline == nil)
            events.append("stop")
        }
        precondition(timer.deadline == nil && timer.failure == nil)
        for minutes in [0, -1, 1441, Int.max] { timer.schedule(minutes: minutes) }
        precondition(events.isEmpty && pending == nil && changes == 0)
        timer.schedule(minutes: 1)
        let old = pending!
        precondition(abs(timer.deadline!.timeIntervalSinceNow - 60) < 1 && old.fireDate == timer.deadline)
        timer.schedule(minutes: 1440)
        precondition(abs(timer.deadline!.timeIntervalSinceNow - 86_400) < 1)
        precondition(!old.isValid && pending!.isValid)
        old.fire()
        precondition(events == ["begin", "release", "begin"])
        pending!.fire()
        pending!.fire()
        precondition(events == ["begin", "release", "begin", "release", "stop", "sleep"])
        precondition(timer.deadline == nil && timer.failure == nil && changes == 3)

        // 无待命回调也能执行。失败不重试，下次设置会清除错误。
        events.removeAll()
        timer.beforeSleep = nil
        error = "模拟拒绝"
        timer.schedule(minutes: 10)
        pending!.fire()
        pending!.fire()
        precondition(timer.deadline == nil && timer.failure == error)
        precondition(events == ["begin", "release", "sleep"])
        error = nil
        timer.schedule(minutes: 30)
        precondition(timer.failure == nil)
        timer.cancel()
        timer.cancel()
        pending!.fire()
        precondition(events == ["begin", "release", "sleep", "begin", "release"])

        events.removeAll()
        for name in [NSWorkspace.willSleepNotification, NSWorkspace.didWakeNotification] {
            timer.schedule(minutes: 15)
            center.post(name: NSWorkspace.screensDidSleepNotification, object: nil)
            precondition(timer.deadline != nil)
            center.post(name: name, object: nil)
            precondition(timer.deadline == nil && !pending!.isValid)
            pending!.fire()
        }
        // 即使唤醒消息尚未送达，也不能在唤醒后补睡。
        timer.schedule(minutes: 20)
        slept += 20
        pending!.fire()
        precondition(timer.deadline == nil && events == Array(repeating: ["begin", "release"], count: 3).flatMap { $0 })

        events.removeAll()
        timer.beforeSleep = { timer.cancel() }
        timer.schedule(minutes: 5)
        let previousChanges = changes
        pending!.fire()
        precondition(events == ["begin", "release"] && changes == previousChanges + 1)
        timer.beforeSleep = { timer.schedule(minutes: 40) }
        timer.schedule(minutes: 5)
        pending!.fire()
        precondition(timer.deadline != nil && pending!.isValid && !events.contains("sleep"))
        timer.beforeSleep = nil
        let last = pending!
        timer.shutdown()
        timer.shutdown()
        last.fire()
        timer.schedule(minutes: 1)
        precondition(!last.isValid && timer.deadline == nil && pending === last)
        precondition(events == Array(repeating: ["begin", "release"], count: 3).flatMap { $0 })

        events.removeAll()
        var released: SystemSleepTimer? = makeTimer()
        released?.schedule(minutes: 30)
        released = nil
        pending!.fire()
        precondition(!pending!.isValid && events == ["begin", "release"])
        print("PASS: 设时边界、改时、到期顺序、取消、请求失败、提前睡眠、延迟唤醒通知、重入、退出与释放。仅模拟执行。")
    }
}
