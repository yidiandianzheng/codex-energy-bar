import AppKit
import Combine
import Foundation

/// 1.5.20 / 109 的 P0-1 现场故障：内存里的自动隐藏偏好与磁盘分叉，
/// 于是「用户看到的竖条」和「CLI 报的策略」对不上。
///
/// `SelfTest` 里已有的断言是**手动调用** `syncAutoHideFromDefaults()`，
/// 覆盖不到「磁盘被外部改写 → `UserDefaults.didChangeNotification` → 观察者 → 内存追上」
/// 这条真正的修复路径，也覆盖不到「自己写盘不会被自己的通知绕回来」。
/// 这个测试就补这两条，外加 `tick()` 的兜底轮询与 `deinit` 摘观察者。
///
/// 不联网、不读钥匙串、不写用户真实偏好：全部走临时 UserDefaults suite。
@main
struct AutoHideObserverTests {
    static func main() {
        _ = NSApplication.shared
        NSApplication.shared.setActivationPolicy(.prohibited)

        var failures: [String] = []
        func check(_ condition: Bool, _ message: String) {
            if !condition { failures.append(message) }
        }

        // ── 1. 外部改写 → 通知 → 内存追上（观察者路径）────────────────────
        do {
            let suite = "compute-ring.qa.autohide.observer." + UUID().uuidString
            guard let defaults = UserDefaults(suiteName: suite) else {
                print("Auto-hide observer test failed: could not create the defaults suite")
                exit(1)
            }
            defer { UserDefaults.standard.removePersistentDomain(forName: suite) }
            defaults.removePersistentDomain(forName: suite)

            let store = EnergyStore(defaults: defaults, now: .now, startsTimers: false,
                                    nightWatch: NightWatchController())
            check(store.autoHideInactiveAccounts, "auto-hide starts on when the key is absent")

            var publishedCount = 0
            let probe = store.$autoHideInactiveAccounts
                .dropFirst()
                .sink { _ in publishedCount += 1 }

            // 外部进程改写磁盘（`defaults write`、自动化脚本、另一份 App 副本）。
            AccountVisibilityPreference.save(false, defaults: defaults)
            drainMainQueue()
            check(!store.autoHideInactiveAccounts,
                  "an external write must reach memory through UserDefaults.didChangeNotification")
            check(publishedCount == 1,
                  "the observer must publish exactly one policy change, got \(publishedCount)")
            check(!AccountVisibilityPreference.load(defaults: defaults),
                  "syncing an external write must never write the value back to disk")

            // 再翻一次（写 false 再写 true）：内存必须跟着回弹，且没有抖动。
            AccountVisibilityPreference.save(true, defaults: defaults)
            drainMainQueue()
            check(store.autoHideInactiveAccounts, "flipping the key back must flip memory back")
            check(publishedCount == 2, "each external flip publishes exactly once, got \(publishedCount)")

            // ── 2. 自己写盘：不能被自己的通知绕回来 ──────────────────────
            store.setAutoHideInactiveAccounts(false)
            check(!store.autoHideInactiveAccounts && !AccountVisibilityPreference.load(defaults: defaults),
                  "the menu toggle writes through to disk and memory together")
            let countAfterToggle = publishedCount
            drainMainQueue()
            check(store.autoHideInactiveAccounts == false,
                  "the notification from our own write must not flip memory back")
            check(publishedCount == countAfterToggle,
                  "our own write must not publish a second, redundant policy change")
            check(!store.syncAutoHideFromDefaults(),
                  "after our own write, memory and disk agree, so a sync is a no-op")

            // ── 3. 同值重复写：内存不动，磁盘被修回一致 ───────────────────
            // 构造分叉：外部把磁盘改成 true，但内存仍是 false，然后 UI 又设了一次 false。
            AccountVisibilityPreference.save(true, defaults: defaults)
            store.setAutoHideInactiveAccounts(false)
            check(!store.autoHideInactiveAccounts,
                  "setting the same value twice keeps the in-memory policy")
            check(!AccountVisibilityPreference.load(defaults: defaults),
                  "setting the same value twice repairs the disk/memory divergence")
            let countAfterRepair = publishedCount
            drainMainQueue()
            check(publishedCount == countAfterRepair,
                  "repairing the disk for an already-applied value must not republish the policy")

            // ── 4. tick() 兜底：通知没送达时，15 秒轮询也要追上 ──────────
            // 直接改 defaults 用一个新 suite 的独立 store，避免受观察者影响：
            // 这里只验证 tick 自己会读盘。
            let fallbackSuite = "compute-ring.qa.autohide.tick." + UUID().uuidString
            defer { UserDefaults.standard.removePersistentDomain(forName: fallbackSuite) }
            if let fallbackDefaults = UserDefaults(suiteName: fallbackSuite) {
                fallbackDefaults.removePersistentDomain(forName: fallbackSuite)
                let fallbackStore = EnergyStore(defaults: fallbackDefaults, now: .now, startsTimers: false,
                                                nightWatch: NightWatchController())
                AccountVisibilityPreference.save(false, defaults: fallbackDefaults)
                fallbackStore.tick(now: Date())
                check(!fallbackStore.autoHideInactiveAccounts,
                      "the 15 s clock tick must catch a persisted preference that never notified")
                fallbackStore.tick(now: Date().addingTimeInterval(15))
                check(!fallbackStore.autoHideInactiveAccounts,
                      "a repeated tick with an unchanged preference must stay stable")
            } else {
                failures.append("could not create the fallback defaults suite")
            }

            // ── 5. deinit 摘观察者：释放后写盘不得崩溃或回调僵尸对象 ──────
            do {
                weak var weakStore: EnergyStore?
                do {
                    let shortLived = EnergyStore(defaults: defaults, now: .now, startsTimers: false,
                                                 nightWatch: NightWatchController())
                    weakStore = shortLived
                    check(shortLived.autoHideInactiveAccounts == false,
                          "the short-lived store reads the persisted value at launch")
                }
                check(weakStore == nil, "a released store must actually deallocate (no observer retain cycle)")
                // 存储已经释放，此刻再改磁盘：观察者若没摘干净，这里会崩溃或回调已释放对象。
                AccountVisibilityPreference.save(true, defaults: defaults)
                drainMainQueue()
                check(weakStore == nil, "a write after deinit must not resurrect or crash the store")
            }

            withExtendedLifetime(probe) {}
        }

        if failures.isEmpty {
            print("Auto-hide observer tests passed: notification sync, no self-notification loop, "
                  + "disk repair, tick fallback and deinit teardown")
        } else {
            for failure in failures { print("Auto-hide observer test failed: \(failure)") }
            exit(1)
        }
    }

    /// 把主队列里待执行的 `Task { @MainActor in … }` 全部排空。
    /// 观察者用 `queue: .main` + `Task`，所以必须真的转几圈 runloop，不能只 sleep，
    /// 也不能用信号量等主队列（会直接死锁）。
    static func drainMainQueue(seconds: TimeInterval = 0.4) {
        let deadline = Date().addingTimeInterval(seconds)
        while Date() < deadline {
            RunLoop.main.run(until: Date().addingTimeInterval(0.02))
        }
    }
}
