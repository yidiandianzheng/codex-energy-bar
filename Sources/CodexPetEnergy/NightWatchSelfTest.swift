import Foundation

@MainActor enum NightWatchSelfTest {
    static func check(into failures: inout [String]) {
        func expect(_ condition: Bool, _ message: String) { if !condition { failures.append("night watch: " + message) } }
        func immediate(_ action: @escaping () -> Bool) -> NightWatchController.SleepRequest {
            { completion in
                completion(action() ? .success : .failed)
                return NightWatchTestCancellation()
            }
        }

        let suite = "compute-ring.recovery-selftest." + UUID().uuidString
        let recoveryDefaults = UserDefaults(suiteName: suite)!
        defer { recoveryDefaults.removePersistentDomain(forName: suite) }
        let record = DisplayBrightnessRecovery(id: "disconnected-test-screen", method: "ddc", brightness: 53)
        recoveryDefaults.set(try! JSONEncoder().encode([record]), forKey: DisplayOffController.recoveryKey)
        let firstRecovery = DisplayOffController(defaults: recoveryDefaults, registerShortcut: false)
        expect(firstRecovery.recovery == [record], "saved original brightness survives a fresh controller")
        firstRecovery.restorePending()
        expect(firstRecovery.recovery == [record], "disconnected screen recovery is retained")

        let pluggedIn = BatteryStatus(hasBattery: true, isOnBattery: false, percentage: 5)
        var sleepCount = 0
        let controller = NightWatchController(sleepRequest: immediate { sleepCount += 1; return true },
                                              battery: { pluggedIn }, installRecoveryShortcut: false)
        expect(!controller.isActive && controller.startedAt == nil, "starts inactive")
        controller.start()
        expect(controller.isActive && controller.startedAt != nil, "start acquires wake lock")
        expect(sleepCount == 1, "dark start requests actual display sleep once")
        controller.start()
        expect(sleepCount == 1, "repeated start is idempotent")
        controller.stop()
        expect(!controller.isActive && controller.startedAt == nil, "stop releases wake lock")
        controller.stop()
        expect(sleepCount == 1, "stop does not force display to wake")

        let store = SelfTest.makeStore(nightWatch: controller)
        store.activate(.nightWatch)
        expect(!store.isNightWatchActive && store.isNightWatchConfirming, "first Mini tap only asks for confirmation")
        expect(store.nightWatchConfirmRemaining == 3, "confirmation starts a 3-second countdown")
        store.activate(.nightWatch)
        expect(store.isNightWatchActive && store.nightWatchStartedAt != nil, "second Mini tap starts standby")
        expect(sleepCount == 2, "store activation reaches display sleep request")
        store.tick(now: Date().addingTimeInterval(61))
        expect(store.nightWatchElapsedText == "已待命 1 分钟", "elapsed text follows app clock")
        store.activate(.nightWatch)
        expect(store.isNightWatchActive && store.isNightWatchConfirming, "first stop tap keeps standby running")
        store.activate(.nightWatch)
        expect(!store.isNightWatchActive && store.nightWatchElapsedText == nil, "second stop tap stops standby")
        store.activate(.nightWatch)
        store.activate(.page(.radar))
        expect(!store.isNightWatchConfirming && !store.isNightWatchActive, "navigating away cancels confirmation")

        var battery = BatteryStatus(hasBattery: true, isOnBattery: false, percentage: 10)
        let autoController = NightWatchController(sleepRequest: immediate { true },
                                                  battery: { battery }, installRecoveryShortcut: false)
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        var sleepAlarm: Timer?
        var sleepRequests = 0
        var activeWhenSleepRequested: Bool?
        let simulated = SystemSleepTimer(notifications: NotificationCenter(), addTimer: { sleepAlarm = $0 },
            beginActivity: { {} }, requestSleep: {
                activeWhenSleepRequested = autoController.isActive
                sleepRequests += 1
                return "模拟请求失败"
            }, sleptSeconds: { 0 })
        let timed = EnergyStore(defaults: recoveryDefaults, startsTimers: false, nightWatch: autoController,
                                sleepTimer: simulated)
        timed.setNightWatchMode(.visible)
        timed.toggleNightWatch()
        timed.scheduleSleep(minutes: 120)
        expect(timed.isNightWatchActive && abs((timed.sleepDeadline?.timeIntervalSinceNow ?? 0) - 7200) < 2,
               "two-hour timer leaves current standby running")
        timed.cancelSleep()
        sleepAlarm?.fire()
        expect(sleepRequests == 0 && timed.isNightWatchActive, "cancel only cancels the timer")
        timed.scheduleSleep(minutes: 120)
        sleepAlarm?.fire()
        expect(activeWhenSleepRequested == false, "standby must stop before requesting system sleep")
        expect(sleepRequests == 1 && !timed.isNightWatchActive && timed.sleepDeadline == nil &&
               timed.sleepProblem == "模拟请求失败", "expiry ends standby and publishes failure without retry")
        timed.scheduleSleep(minutes: 60)
        battery = BatteryStatus(hasBattery: true, isOnBattery: true, percentage: 15)
        timed.tick(now: Date())
        sleepAlarm?.fire()
        expect(sleepRequests == 1 && timed.sleepDeadline == nil && timed.sleepProblem != nil,
               "low battery cancels timer even without standby")
        timed.cancelSleep()
        battery = BatteryStatus(hasBattery: true, isOnBattery: false, percentage: 10)
        timed.setNightWatchMode(.dark)
        autoController.start()
        autoController.checkBattery(now: start.addingTimeInterval(15))
        expect(autoController.isActive, "plugged-in low battery keeps running")
        battery = BatteryStatus(hasBattery: true, isOnBattery: true, percentage: 20)
        autoController.checkBattery(now: start.addingTimeInterval(30))
        expect(autoController.isActive, "battery above threshold keeps running")
        battery = BatteryStatus(hasBattery: true, isOnBattery: true, percentage: 15)
        autoController.checkBattery(now: start.addingTimeInterval(45))
        expect(!autoController.isActive && autoController.autoStopPercent == 15, "low battery releases lock")
        expect(autoController.autoStoppedAt == start.addingTimeInterval(45), "auto stop records the time")
        autoController.start()
        expect(autoController.autoStopPercent == nil && autoController.autoStoppedAt == nil,
               "restart clears the auto stop record")
        autoController.stop()

        let lowBattery = BatteryStatus(hasBattery: true, isOnBattery: true, percentage: 9)
        let lowController = NightWatchController(sleepRequest: immediate { true },
                                                battery: { lowBattery }, installRecoveryShortcut: false)
        let tickStore = SelfTest.makeStore(nightWatch: lowController)
        let lowStart = Date(timeIntervalSince1970: 1_800_000_000)
        tickStore.activate(.nightWatch)
        tickStore.activate(.nightWatch)
        expect(tickStore.isNightWatchActive, "low battery does not block manual start")
        tickStore.tick(now: lowStart.addingTimeInterval(15))
        expect(!tickStore.isNightWatchActive, "app clock applies low battery guard")
        expect(tickStore.nightWatchNoticeText == "电量 9%，已自动关闭", "notice names battery level")
        tickStore.tick(now: lowStart.addingTimeInterval(616))
        expect(tickStore.nightWatchNoticeText == nil, "notice expires after ten minutes")

        var modeSleepCount = 0
        let modeController = NightWatchController(sleepRequest: immediate { modeSleepCount += 1; return true },
                                                  battery: { pluggedIn }, installRecoveryShortcut: false)
        expect(modeController.mode == .dark && modeController.mode.title == "熄屏待命", "sleep mode is default")
        modeController.setMode(.visible)
        modeController.start()
        expect(modeController.isActive && modeSleepCount == 0, "visible start does not sleep displays")
        modeController.setMode(.dark)
        expect(modeController.mode == .dark && modeSleepCount == 1, "switching to dark sleeps displays")
        modeController.setMode(.visible)
        expect(modeController.isActive && modeController.mode == .visible, "visible mode keeps computer active")
        modeController.stop()
        expect(modeSleepCount == 1, "leaving dark mode does not force the display to wake")

        let failedController = NightWatchController(sleepRequest: immediate { false },
                                                    battery: { pluggedIn }, installRecoveryShortcut: false)
        failedController.start()
        expect(!failedController.isActive && failedController.displaySleepFailed,
               "failed display sleep does not leave an unreported active wake lock")
        failedController.setMode(.visible)
        failedController.start()
        failedController.setMode(.dark)
        expect(failedController.isActive && failedController.mode == .visible && failedController.displaySleepFailed,
               "failed transition preserves visible standby and reports failure")
        failedController.stop()

        let requests = NightWatchTestRequests()
        let pending = NightWatchController(sleepRequest: requests.request, battery: { pluggedIn }, installRecoveryShortcut: false)
        pending.start()
        expect(pending.isActive && pending.isRequestingDisplaySleep, "async request returns while pending")
        pending.stop()
        expect(requests.calls[0].handle.cancelled && !pending.isActive && !pending.isRequestingDisplaySleep,
               "stop cancels pending request and clears busy state")
        requests.calls[0].complete(.success)
        expect(!pending.isActive, "late success after stop cannot restart standby")
        pending.start()
        requests.calls[0].complete(.timedOut)
        expect(pending.isActive && pending.isRequestingDisplaySleep && !pending.displaySleepFailed,
               "stale timeout cannot complete the newer attempt")
        requests.calls[1].complete(.success)
        expect(pending.isActive && !pending.isRequestingDisplaySleep && !pending.displaySleepFailed,
               "current success completes busy state")
        pending.stop()
        pending.start()
        requests.calls[2].complete(.timedOut)
        expect(!pending.isActive && pending.displaySleepFailed && pending.displaySleepTimedOut,
               "async timeout releases initial wake lock and reports timeout")
        pending.start()
        requests.calls[3].complete(.failed)
        expect(!pending.isActive && pending.displaySleepFailed && !pending.displaySleepTimedOut,
               "async failure is distinct from timeout")
        pending.setMode(.visible)
        pending.start()
        pending.setMode(.dark)
        expect(pending.isRequestingDisplaySleep, "mode transition is asynchronous")
        requests.calls[4].complete(.failed)
        expect(pending.isActive && pending.mode == .visible && pending.displaySleepFailed,
               "async failed transition restores visible standby")
        pending.setMode(.dark)
        pending.setMode(.visible)
        expect(requests.calls[5].handle.cancelled, "switching out of dark cancels its pending command")
        requests.calls[5].complete(.failed)
        expect(pending.mode == .visible && !pending.displaySleepFailed && !pending.isRequestingDisplaySleep,
               "cancelled transition callback cannot change the selected mode")
        pending.stop()

        let lowRequests = NightWatchTestRequests()
        let lowPending = NightWatchController(sleepRequest: lowRequests.request, battery: { lowBattery }, installRecoveryShortcut: false)
        lowPending.start()
        lowPending.checkBattery(now: start)
        expect(lowRequests.calls[0].handle.cancelled && !lowPending.isActive && lowPending.autoStopPercent == 9,
               "low battery cancels a still-pending command")
        lowRequests.calls[0].complete(.success)
        expect(!lowPending.isActive, "late success after low battery cannot re-enable standby")

        let exitRequests = NightWatchTestRequests()
        let exitController = NightWatchController(sleepRequest: exitRequests.request, battery: { pluggedIn }, installRecoveryShortcut: false)
        let exitStore = SelfTest.makeStore(nightWatch: exitController)
        exitStore.activate(.nightWatch)
        exitStore.activate(.nightWatch)
        var exitCleanupFinished = false
        exitStore.shutdownNightWatch { exitCleanupFinished = true }
        expect(exitRequests.calls[0].handle.cancelled && !exitStore.isNightWatchActive,
               "application shutdown entry cancels command and releases activity")
        expect(!exitCleanupFinished, "normal application quit waits asynchronously for child cleanup")
        exitRequests.calls[0].complete(.success)
        expect(exitCleanupFinished, "completed child cleanup releases the deferred quit")
        exitController.start()
        expect(!exitController.isActive && exitRequests.calls.count == 1,
               "shutdown rejects late completion and future restart")
        exitStore.shutdownNightWatch()

        let cancelledBeforeExit = NightWatchTestRequests()
        let cancelledController = NightWatchController(sleepRequest: cancelledBeforeExit.request,
                                                       battery: { pluggedIn }, installRecoveryShortcut: false)
        cancelledController.start()
        cancelledController.stop()
        var previouslyCancelledCleaned = false
        cancelledController.shutdown { previouslyCancelledCleaned = true }
        expect(!previouslyCancelledCleaned, "quit also waits for a request cancelled before quit")
        cancelledBeforeExit.calls[0].complete(.cancelled)
        expect(previouslyCancelledCleaned, "already-cancelled child completion allows quit")

        let multipleRequests = NightWatchTestRequests()
        let multipleController = NightWatchController(sleepRequest: multipleRequests.request,
                                                      battery: { pluggedIn }, installRecoveryShortcut: false)
        multipleController.start()
        multipleController.stop()
        multipleController.start()
        var multipleCleanupCount = 0
        multipleController.shutdown { multipleCleanupCount += 1 }
        multipleRequests.calls[1].complete(.cancelled)
        expect(multipleCleanupCount == 0, "quit must wait for every outstanding cancelled request")
        multipleRequests.calls[0].complete(.cancelled)
        multipleRequests.calls[0].complete(.cancelled)
        expect(multipleCleanupCount == 1, "cleanup releases quit once even with duplicate stale callbacks")

        let preferenceSuite = "compute-ring.async-mode-selftest." + UUID().uuidString
        let preferenceDefaults = UserDefaults(suiteName: preferenceSuite)!
        defer { preferenceDefaults.removePersistentDomain(forName: preferenceSuite) }
        let preferenceRequests = NightWatchTestRequests()
        let preferenceController = NightWatchController(sleepRequest: preferenceRequests.request,
                                                        battery: { pluggedIn }, installRecoveryShortcut: false)
        let preferenceStore = EnergyStore(defaults: preferenceDefaults, startsTimers: false, nightWatch: preferenceController)
        preferenceStore.setNightWatchMode(.visible)
        preferenceController.start()
        preferenceStore.setNightWatchMode(.dark)
        expect(preferenceStore.nightWatchDisplaySleepPending && preferenceStore.nightWatchNoticeText == "正在请求显示器休眠…",
               "pending command has an honest pending UI state")
        preferenceRequests.calls[0].complete(.timedOut)
        expect(preferenceStore.nightWatchMode == .visible
               && preferenceDefaults.string(forKey: "energy-night-watch-mode") == NightWatchMode.visible.rawValue,
               "async rollback persists the restored visible mode")
        preferenceStore.stopNightWatch()

        let deinitRequests = NightWatchTestRequests()
        var temporary: NightWatchController? = NightWatchController(sleepRequest: deinitRequests.request,
                                                                  battery: { pluggedIn }, installRecoveryShortcut: false)
        weak var releasedController = temporary
        temporary?.start()
        temporary = nil
        expect(releasedController == nil && deinitRequests.calls[0].handle.cancelled,
               "deallocation cancels a command without retaining the controller")
    }
}

private final class NightWatchTestCancellation: DisplaySleepCancellation {
    private(set) var cancelled = false
    func cancel() { cancelled = true }
}

private final class NightWatchTestRequests {
    struct Call {
        let handle: NightWatchTestCancellation
        let complete: (DisplaySleepOutcome) -> Void
    }
    private(set) var calls: [Call] = []
    func request(_ complete: @escaping (DisplaySleepOutcome) -> Void) -> DisplaySleepCancellation {
        let handle = NightWatchTestCancellation()
        calls.append(Call(handle: handle, complete: complete))
        return handle
    }
}
