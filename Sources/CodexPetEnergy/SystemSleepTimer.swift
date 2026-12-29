import AppKit
import IOKit.pwr_mgt

/// 仅在本次进程中有效。到点先释放自己的断言，再让调用方结束待命。
@MainActor
final class SystemSleepTimer {
    var onChange: (() -> Void)?
    var beforeSleep: (() -> Void)?
    private(set) var deadline: Date?
    private(set) var failure: String?

    private let notifications: NotificationCenter
    private let addTimer: (Timer) -> Void
    private let beginActivity: () -> () -> Void
    private let requestSleep: () -> String?
    private let sleptSeconds: () -> TimeInterval
    private var observers: [NSObjectProtocol] = []
    private var timer: Timer?
    private var endActivity: (() -> Void)?
    private var generation = UUID()
    private var isShuttingDown = false
    private var isFiring = false

    convenience init() {
        self.init(
            notifications: NSWorkspace.shared.notificationCenter,
            addTimer: { RunLoop.main.add($0, forMode: .common) },
            beginActivity: {
                let token = ProcessInfo.processInfo.beginActivity(
                    options: [.idleSystemSleepDisabled], reason: "算力环定时睡眠倒计时")
                return { ProcessInfo.processInfo.endActivity(token) }
            },
            requestSleep: {
                let connection = IOPMFindPowerManagement(mach_port_t(MACH_PORT_NULL))
                guard connection != 0 else { return "无法连接 Mac 电源管理服务" }
                defer { IOServiceClose(connection) }
                let status = IOPMSleepSystem(connection)
                return status == kIOReturnSuccess ? nil : "Mac 睡眠请求失败（\(status)）"
            },
            sleptSeconds: {
                // 唤醒通知可能排在已过期的计时器之后。前者计入睡眠，后者只计清醒时间。
                let continuous = clock_gettime_nsec_np(CLOCK_MONOTONIC_RAW)
                let awake = clock_gettime_nsec_np(CLOCK_UPTIME_RAW)
                return (Double(continuous) - Double(awake)) / 1e9
            }
        )
    }

    init(notifications: NotificationCenter, addTimer: @escaping (Timer) -> Void,
         beginActivity: @escaping () -> () -> Void, requestSleep: @escaping () -> String?,
         sleptSeconds: @escaping () -> TimeInterval) {
        self.notifications = notifications
        self.addTimer = addTimer
        self.beginActivity = beginActivity
        self.requestSleep = requestSleep
        self.sleptSeconds = sleptSeconds
        for name in [NSWorkspace.willSleepNotification, NSWorkspace.didWakeNotification] {
            observers.append(notifications.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    if self?.deadline != nil { self?.cancel() }
                }
            })
        }
    }

    func schedule(minutes: Int) {
        guard (1...1440).contains(minutes) else { return }
        schedule(at: Date().addingTimeInterval(Double(minutes) * 60))
    }

    // 本机升级时按原定绝对时间续接，避免按整分钟取整或重新计满。
    func schedule(at date: Date) {
        let remaining = date.timeIntervalSinceNow
        guard !isShuttingDown, remaining > 0, remaining <= 86400 else { return }
        reset()
        let id = generation
        let sleptAtStart = sleptSeconds()
        deadline = date
        endActivity = beginActivity()
        let pending = Timer(fire: date, interval: 0, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.fire(id: id, sleptAtStart: sleptAtStart) }
        }
        timer = pending
        addTimer(pending)
        onChange?()
    }

    func cancel() {
        let changed = deadline != nil || failure != nil || isFiring
        reset()
        if changed { onChange?() }
    }

    func shutdown() {
        isShuttingDown = true
        observers.forEach { notifications.removeObserver($0) }
        observers.removeAll()
        cancel()
    }

    private func fire(id: UUID, sleptAtStart: TimeInterval) {
        guard generation == id, deadline != nil else { return }
        guard sleptSeconds() - sleptAtStart < 0.1 else { cancel(); return }
        reset()
        let firing = generation
        isFiring = true
        beforeSleep?()
        // 回调可能同步取消、改时或退出。旧请求不能覆盖新状态。
        guard generation == firing else { return }
        let error = requestSleep()
        guard generation == firing else { return }
        isFiring = false
        failure = error
        onChange?()
    }

    private func reset() {
        generation = UUID()
        isFiring = false
        timer?.invalidate()
        timer = nil
        deadline = nil
        failure = nil
        let release = endActivity
        endActivity = nil
        release?()
    }

    deinit {
        timer?.invalidate()
        endActivity?()
        observers.forEach { notifications.removeObserver($0) }
    }
}
