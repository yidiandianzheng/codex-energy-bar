import Foundation
import CoreGraphics

/// 专注倒计时：默认工作 45 分钟、休息 5 分钟，休息结束自动进入下一轮。
///
/// 这里只放值逻辑（状态机 + 文本格式化 + 持久化），不碰 AppKit / SwiftUI，
/// 因此可以单独编译做回归（见 `scripts/test-focus-timer.sh`）。休息提醒
/// 等副作用由 `WorkSessionController` 负责，便于离线测试。
enum WorkSessionPhase: String, Codable, Equatable {
    case idle
    case working
    case resting

    var title: String {
        switch self {
        case .idle: "未开始"
        case .working: "专注中"
        case .resting: "休息中"
        }
    }
}

struct WorkSessionSettings: Equatable {
    var workMinutes: Int
    var breakMinutes: Int

    static let defaultWorkMinutes = 45
    static let defaultBreakMinutes = 5
    /// 菜单里的可选时长，避免用户填出 0 或几小时的极端值。
    static let workChoices = [25, 45, 60, 90]
    static let breakChoices = [5, 10, 15]
    static let `default` = WorkSessionSettings(
        workMinutes: defaultWorkMinutes,
        breakMinutes: defaultBreakMinutes
    )

    var workDuration: TimeInterval { TimeInterval(workMinutes * 60) }
    var breakDuration: TimeInterval { TimeInterval(breakMinutes * 60) }

    /// 夹到 5…180 分钟，读坏的偏好不会变成 0 秒一轮。
    func normalized() -> WorkSessionSettings {
        WorkSessionSettings(
            workMinutes: min(max(workMinutes, 5), 180),
            breakMinutes: min(max(breakMinutes, 1), 60)
        )
    }
}

enum WorkSessionEvent: Equatable {
    case started
    case paused
    case resumed
    case reset
    case workFinished(overdue: TimeInterval)
    case breakFinished(overdue: TimeInterval)
    case skippedBreak
    case postponed(seconds: TimeInterval)
}

struct WorkSessionState: Equatable {
    var phase: WorkSessionPhase = .idle
    /// 当前阶段的结束时刻；暂停或未开始时为 nil。
    var deadline: Date?
    var isPaused = false
    /// 暂停瞬间剩下的秒数，继续时用它重算 deadline。
    var pausedRemaining: TimeInterval = 0
    /// 本次运行已完成的工作轮数，只用于展示，重置计时不清零。
    var completedRounds = 0
    /// 本次休息已推迟次数（每轮休息最多一次，与 Stretchly 一致）。
    var postponesUsed = 0

    /// 休息卡片上的「推迟 5 分钟」。
    static let postponeSeconds: TimeInterval = 300
    /// 迟到超过这个时长（睡觉、合盖、退出应用）只切状态，不响铃打扰。
    static let quietOverdue: TimeInterval = 120

    /// 已完成一轮但推迟了提醒。复用原快照里的次数，旧版休息快照仍可恢复。
    var isDeferred: Bool { phase == .working && postponesUsed > 0 }

    var isActive: Bool { phase != .idle }

    func remaining(now: Date, settings: WorkSessionSettings) -> TimeInterval {
        if isPaused { return max(0, pausedRemaining) }
        if let deadline { return max(0, deadline.timeIntervalSince(now)) }
        return phase == .idle ? settings.workDuration : 0
    }

    func remainingText(now: Date, settings: WorkSessionSettings) -> String {
        WorkSessionClock.text(remaining(now: now, settings: settings))
    }

    /// 本轮进度 0…1，用于休息卡片的细横条。
    func progress(now: Date, settings: WorkSessionSettings) -> Double {
        let total = phase == .resting ? settings.breakDuration : settings.workDuration
        guard total > 0 else { return 0 }
        return min(max(1 - remaining(now: now, settings: settings) / total, 0), 1)
    }
}

enum WorkSessionClock {
    /// 倒计时文本：不足一小时显示 `MM:SS`，否则 `H:MM:SS`。
    /// 向上取整，避免还剩 0.4 秒时就显示 00:00。
    static func text(_ seconds: TimeInterval) -> String {
        let total = max(0, Int(seconds.rounded(.up)))
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let secs = total % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, secs)
        }
        return String(format: "%02d:%02d", minutes, secs)
    }
}

/// 状态机。所有方法都接收 `now`，不读系统时钟，测试可以随便造时间。
struct WorkSessionEngine {
    private(set) var state: WorkSessionState
    private(set) var settings: WorkSessionSettings

    init(settings: WorkSessionSettings = .default, state: WorkSessionState = .init()) {
        self.settings = settings.normalized()
        self.state = state
    }

    /// 改时长只在空闲或暂停时立刻生效；正在跑的一轮保持原长度，
    /// 免得用户刚改设置就被截断或凭空延长。下一轮按新时长开始。
    mutating func updateSettings(_ newSettings: WorkSessionSettings) -> [WorkSessionEvent] {
        let normalized = newSettings.normalized()
        guard normalized != settings else { return [] }
        settings = normalized
        if state.phase == .idle {
            state.pausedRemaining = 0
        }
        return []
    }

    mutating func start(now: Date) -> [WorkSessionEvent] {
        guard state.phase == .idle else { return [] }
        state = WorkSessionState(
            phase: .working,
            deadline: now.addingTimeInterval(settings.workDuration),
            completedRounds: state.completedRounds
        )
        return [.started]
    }

    mutating func pause(now: Date) -> [WorkSessionEvent] {
        guard state.phase != .idle, !state.isPaused, let deadline = state.deadline else { return [] }
        state.pausedRemaining = max(0, deadline.timeIntervalSince(now))
        state.deadline = nil
        state.isPaused = true
        return [.paused]
    }

    mutating func resume(now: Date) -> [WorkSessionEvent] {
        guard state.phase != .idle, state.isPaused else { return [] }
        state.deadline = now.addingTimeInterval(max(0, state.pausedRemaining))
        state.isPaused = false
        return [.resumed]
    }

    mutating func reset() -> [WorkSessionEvent] {
        guard state.phase != .idle else { return [] }
        state = WorkSessionState(completedRounds: state.completedRounds)
        return [.reset]
    }

    /// 提前结束休息，直接进入下一轮工作。
    mutating func skipBreak(now: Date) -> [WorkSessionEvent] {
        guard state.phase == .resting || state.isDeferred else { return [] }
        beginWork(now: now)
        return [.skippedBreak]
    }

    /// 每轮休息只能推迟一次，避免一直推迟等于没有提醒。
    mutating func postponeBreak(now: Date) -> [WorkSessionEvent] {
        guard state.phase == .resting, !state.isPaused, state.postponesUsed < 1 else { return [] }
        state.phase = .working
        state.deadline = now.addingTimeInterval(WorkSessionState.postponeSeconds)
        state.postponesUsed += 1
        return [.postponed(seconds: WorkSessionState.postponeSeconds)]
    }

    /// 每秒调用一次。到点后切换阶段并从「现在」重新计时：
    /// 电脑睡眠或应用没运行时不该把休息时间也睡过去。
    mutating func tick(now: Date) -> [WorkSessionEvent] {
        guard let deadline = state.deadline, !state.isPaused, now >= deadline else { return [] }
        let overdue = now.timeIntervalSince(deadline)
        switch state.phase {
        case .working:
            if !state.isDeferred { state.completedRounds += 1 }
            state.phase = .resting
            state.deadline = now.addingTimeInterval(settings.breakDuration)
            return [.workFinished(overdue: overdue)]
        case .resting:
            beginWork(now: now)
            return [.breakFinished(overdue: overdue)]
        case .idle:
            state.deadline = nil
            return []
        }
    }

    private mutating func beginWork(now: Date) {
        state.phase = .working
        state.deadline = now.addingTimeInterval(settings.workDuration)
        state.isPaused = false
        state.pausedRemaining = 0
        state.postponesUsed = 0
    }
}

/// 本机持久化：退出应用或重启后接着上一轮，而不是从 45 分钟重新开始。
enum WorkSessionPersistence {
    static let snapshotKey = "energy-focus-session"
    static let fishEnabledKey = "energy-focus-fish-enabled"
    static let rowVisibleKey = "energy-focus-row-enabled"

    struct Snapshot: Codable, Equatable {
        var phase: WorkSessionPhase
        var deadline: Date?
        var isPaused: Bool
        var pausedRemaining: TimeInterval
        var completedRounds: Int
        var postponesUsed: Int
        var workMinutes: Int
        var breakMinutes: Int

        var settings: WorkSessionSettings {
            WorkSessionSettings(workMinutes: workMinutes, breakMinutes: breakMinutes)
        }

        var state: WorkSessionState {
            WorkSessionState(
                phase: phase,
                deadline: deadline,
                isPaused: isPaused,
                pausedRemaining: pausedRemaining,
                completedRounds: completedRounds,
                postponesUsed: postponesUsed
            )
        }
    }

    static func load(defaults: UserDefaults, now: Date) -> Snapshot? {
        guard let data = defaults.data(forKey: snapshotKey),
              let stored = try? JSONDecoder().decode(Snapshot.self, from: data) else { return nil }
        var snapshot = stored
        snapshot.workMinutes = stored.settings.normalized().workMinutes
        snapshot.breakMinutes = stored.settings.normalized().breakMinutes
        // 关机或长期退出后回来：到点已久的一轮直接作废，别一启动就响铃。
        if !snapshot.isPaused, let deadline = snapshot.deadline,
           now.timeIntervalSince(deadline) > WorkSessionState.quietOverdue {
            snapshot.phase = .idle
            snapshot.deadline = nil
            snapshot.pausedRemaining = 0
            snapshot.postponesUsed = 0
        }
        if snapshot.phase == .idle {
            snapshot.deadline = nil
            snapshot.isPaused = false
            snapshot.pausedRemaining = 0
        }
        return snapshot
    }

    static func save(_ snapshot: Snapshot, defaults: UserDefaults) {
        guard let data = try? JSONEncoder().encode(snapshot) else { return }
        defaults.set(data, forKey: snapshotKey)
    }
}

/// 14 秒试演和实际休息使用同一时间轴。中段停在站稳的一帧，倒数 4 秒再接上退场。
struct FishBreakTiming {
    let elapsed: TimeInterval
    let remaining: TimeInterval
    var pose: TimeInterval {
        if remaining < 4 { return min(14, 14 - max(0, remaining)) }
        return min(10, max(0, elapsed))
    }
    var quiet: Bool { elapsed >= 10 && remaining >= 4 }
}

/// 全屏工作和全屏播放分开处理。仅使用前台应用的窗口矩形，不读取网页内容。
enum RestPresentation {
    static func shouldWait(app: String?, target: CGRect, windows: [CGRect]) -> Bool {
        guard windows.contains(where: { $0.contains(target) }) else { return false }
        // Chrome 的普通全屏工作区在屏幕上沿另有工具栏。隐藏工具栏的播放模式仍暂缓。
        if app == "com.google.Chrome", windows.contains(where: {
            abs($0.minY - target.minY) <= 3 && $0.width >= target.width * 0.95 &&
            $0.height >= 60 && $0.height < target.height * 0.2 && $0.intersects(target)
        }) { return false }
        return true
    }
}
