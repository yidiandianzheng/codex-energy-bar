import Foundation
import IOKit.ps

/// 本机电池读数，只用于低电量保护，不写入任何存储或日志。
struct BatteryStatus: Equatable {
    var hasBattery: Bool
    var isOnBattery: Bool
    var percentage: Int?

    static let unavailable = BatteryStatus(hasBattery: false, isOnBattery: false, percentage: nil)

    /// 使用电池且电量不高于阈值时返回电量，插电或无电池时返回 nil。
    func lowBatteryPercent(threshold: Int) -> Int? {
        guard hasBattery, isOnBattery, let percentage, percentage <= threshold else { return nil }
        return percentage
    }
}

/// 只阻止电脑空闲睡眠；熄屏模式通过系统命令让显示器进入休眠。
/// 屏幕唤醒后的锁定行为遵循 macOS 设置；锁屏可能阻断桌面自动化。
/// 关闭待命只释放防睡眠断言，不强制唤醒或修改显示器亮度。
enum NightWatchMode: String, CaseIterable {
    // 沿用已有 rawValue，以兼容已保存的待命方式与 CLI。
    case dark, visible
    var title: String { self == .dark ? "熄屏待命" : "可视待命" }
}

@MainActor
final class NightWatchController {
    static let lowBatteryPercent = 15
    typealias SleepRequest = (@escaping (DisplaySleepOutcome) -> Void) -> DisplaySleepCancellation

    private(set) var mode: NightWatchMode = .dark
    private(set) var isActive = false
    private(set) var startedAt: Date?
    private(set) var displaySleepFailed = false
    private(set) var displaySleepTimedOut = false
    private(set) var isRequestingDisplaySleep = false
    /// 最近一次因低电量自动关闭的时间与电量；手动开/关会清除。
    private(set) var autoStoppedAt: Date?
    private(set) var autoStopPercent: Int?
    var onChange: (() -> Void)?

    // 只保留旧版亮度归零遗留的恢复能力，不再改变亮度或覆盖屏幕。
    private var displayController: DisplayOffController?
    var displayStatuses: [DisplayDimmingStatus] { displayController?.recovery.isEmpty == false ? displayController?.statuses ?? [] : [] }
    var pendingBrightnessRecovery: Bool { !(displayController?.recovery.isEmpty ?? true) }
    var recoveryShortcutAvailable: Bool { displayController?.shortcutAvailable ?? false }

    func recoverDisplayBrightness() {
        if isActive { stop() }
        displayController?.restorePending()
        onChange?()
    }

    private var activityToken: NSObjectProtocol?
    private let requestDisplaySleep: SleepRequest
    private let battery: () -> BatteryStatus
    private var pendingSleep: DisplaySleepCancellation?
    private var pendingSleepID: UUID?
    private var isShuttingDown = false
    private var outstandingSleepIDs: Set<UUID> = []
    private var shutdownCompletions: [() -> Void] = []

    init(sleepRequest: @escaping SleepRequest = { DisplaySleepCommand.run(completion: $0) },
         battery: @escaping () -> BatteryStatus = NightWatchController.readBattery,
         installRecoveryShortcut: Bool = true) {
        self.requestDisplaySleep = sleepRequest
        self.battery = battery
        if installRecoveryShortcut {
            let recovery = DisplayOffController()
            displayController = recovery
            recovery.onRestoreRequested = { [weak self] in self?.recoverDisplayBrightness() }
        }
    }

    func setMode(_ newMode: NightWatchMode) {
        guard !isShuttingDown, newMode != mode else { return }
        let previous = mode
        cancelPendingSleep()
        mode = newMode
        displaySleepFailed = false
        displaySleepTimedOut = false
        if isActive {
            acquireActivity()
            if newMode == .dark { beginDisplaySleep(rollbackMode: previous) }
        }
        onChange?()
    }

    func toggle() {
        if isActive { stop() } else { start() }
    }

    func start() {
        guard !isShuttingDown, !isActive else { return }
        // 尝试修复旧版留下的亮度记录；失败仍可用系统显示器休眠。
        displayController?.restorePending()
        acquireActivity()
        isActive = true
        startedAt = .now
        autoStoppedAt = nil
        autoStopPercent = nil
        displaySleepFailed = false
        displaySleepTimedOut = false
        if mode == .dark { beginDisplaySleep(rollbackMode: nil) }
        onChange?()
    }

    func stop() {
        stop(autoStoppedPercent: nil, now: .now)
    }

    /// Application termination must cancel an outstanding command immediately;
    /// no completion arriving after shutdown may restart standby.
    func shutdown(completion: (() -> Void)? = nil) {
        if let completion { shutdownCompletions.append(completion) }
        isShuttingDown = true
        stop()
        finishShutdownIfReady()
    }

    /// 由应用时钟周期性调用：插电或高于阈值时继续，低电量时自动退出。
    var lowBatteryReading: Int? { battery().lowBatteryPercent(threshold: Self.lowBatteryPercent) }

    func checkBattery(now: Date) {
        guard isActive, let percent = lowBatteryReading else { return }
        stop(autoStoppedPercent: percent, now: now)
    }

    private func stop(autoStoppedPercent: Int?, now: Date) {
        cancelPendingSleep()
        guard isActive else { return }
        if let activityToken { ProcessInfo.processInfo.endActivity(activityToken) }
        activityToken = nil
        isActive = false
        startedAt = nil
        self.autoStoppedAt = autoStoppedPercent == nil ? nil : now
        self.autoStopPercent = autoStoppedPercent
        onChange?()
    }

    private func cancelPendingSleep() {
        // Invalidate first: cancellation itself is allowed to complete inline.
        pendingSleepID = nil
        isRequestingDisplaySleep = false
        let pending = pendingSleep
        pendingSleep = nil
        pending?.cancel()
    }

    private func beginDisplaySleep(rollbackMode: NightWatchMode?) {
        cancelPendingSleep()
        let id = UUID()
        pendingSleepID = id
        outstandingSleepIDs.insert(id)
        isRequestingDisplaySleep = true
        let request = requestDisplaySleep { [weak self] outcome in
            if Thread.isMainThread {
                MainActor.assumeIsolated { self?.finishDisplaySleep(outcome, id: id, rollbackMode: rollbackMode) }
            } else {
                DispatchQueue.main.async { [weak self] in
                    self?.finishDisplaySleep(outcome, id: id, rollbackMode: rollbackMode)
                }
            }
        }
        // Test doubles may finish inline before their handle is returned.
        if pendingSleepID == id { pendingSleep = request }
        else { request.cancel() }
    }

    private func finishDisplaySleep(_ outcome: DisplaySleepOutcome, id: UUID, rollbackMode: NightWatchMode?) {
        outstandingSleepIDs.remove(id)
        if isShuttingDown {
            finishShutdownIfReady()
            return
        }
        guard pendingSleepID == id, !isShuttingDown, isActive, mode == .dark else { return }
        pendingSleepID = nil
        pendingSleep = nil
        isRequestingDisplaySleep = false
        if outcome != .success {
            if let rollbackMode {
                mode = rollbackMode
                acquireActivity()
            } else {
                stop()
            }
            displaySleepFailed = true
            displaySleepTimedOut = outcome == .timedOut
        }
        onChange?()
    }

    private func finishShutdownIfReady() {
        guard isShuttingDown, outstandingSleepIDs.isEmpty else { return }
        let callbacks = shutdownCompletions
        shutdownCompletions.removeAll()
        callbacks.forEach { $0() }
    }

    private func acquireActivity() {
        if let activityToken { ProcessInfo.processInfo.endActivity(activityToken) }
        // 暗屏不申请 .idleDisplaySleepDisabled 或 .userInitiated：否则显示器无法休眠。
        let options: ProcessInfo.ActivityOptions = mode == .dark
            ? [.idleSystemSleepDisabled]
            : [.idleSystemSleepDisabled, .idleDisplaySleepDisabled, .userInitiated]
        activityToken = ProcessInfo.processInfo.beginActivity(
            options: options,
            reason: "AI 24小时待命：保持电脑运行，让 AI 后台任务继续执行")
    }

    deinit {
        pendingSleep?.cancel()
        if let activityToken { ProcessInfo.processInfo.endActivity(activityToken) }
    }

    /// 通过 IOKit 读取内置电池；桌面 Mac 没有内置电池，返回不可用。
    nonisolated private static func readBattery() -> BatteryStatus {
        guard let snapshot = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let sources = IOPSCopyPowerSourcesList(snapshot)?.takeRetainedValue() as? [CFTypeRef] else {
            return .unavailable
        }
        for source in sources {
            guard let description = IOPSGetPowerSourceDescription(snapshot, source)?
                    .takeUnretainedValue() as? [String: Any],
                  description[kIOPSTypeKey] as? String == kIOPSInternalBatteryType else { continue }
            let onBattery = description[kIOPSPowerSourceStateKey] as? String == kIOPSBatteryPowerValue
            let percentage: Int?
            if let current = description[kIOPSCurrentCapacityKey] as? Int,
               let maximum = description[kIOPSMaxCapacityKey] as? Int, maximum > 0 {
                percentage = Int((Double(current) / Double(maximum) * 100).rounded())
            } else {
                percentage = nil
            }
            return BatteryStatus(hasBattery: true, isOnBattery: onBattery, percentage: percentage)
        }
        return .unavailable
    }
}
