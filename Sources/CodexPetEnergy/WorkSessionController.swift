import AppKit
import Combine

/// 到点响铃、提醒休息。
///
/// 状态机在 `WorkSession.swift`（纯 Foundation），这里只负责三件副作用：
/// 每秒心跳、系统音效、休息卡片。声音与卡片可以关掉，回归测试用静音实例。
@MainActor
final class WorkSessionController {
    private(set) var engine: WorkSessionEngine
    /// 阶段或剩余时间变化时通知 EnergyStore 同步已发布状态。
    var onChange: (() -> Void)?

    var state: WorkSessionState { engine.state }
    var settings: WorkSessionSettings { engine.settings }
    /// 最近一次心跳 / 动作的时间，用来在任意时刻算剩余时间。
    private(set) var now: Date

    var remainingText: String { engine.state.remainingText(now: now, settings: engine.settings) }

    private let defaults: UserDefaults
    private let playsSound: Bool
    private let showsBreakCard: Bool
    private var ticker: AnyCancellable?
    private var wakeObserver: NSObjectProtocol?
    private let breakCard = BreakReminderPanel()
    private var cardModel: BreakCardModel?
    /// 上一句标语，跨轮次也不重复同一句。
    private var lastSloganText: String?
    /// 播放中的音效要留住引用，否则会被立即释放。
    private var activeSounds: [NSSound] = []

    init(defaults: UserDefaults = .standard, now: Date = .now,
         playsSound: Bool = true, showsBreakCard: Bool = true) {
        self.defaults = defaults
        self.playsSound = playsSound
        self.showsBreakCard = showsBreakCard
        self.now = now
        if let stored = WorkSessionPersistence.load(defaults: defaults, now: now) {
            engine = WorkSessionEngine(settings: stored.settings, state: stored.state)
        } else {
            engine = WorkSessionEngine()
        }
        if engine.state.isActive, !engine.state.isPaused {
            startTicker()
        }
        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick(now: .now) }
        }
    }

    deinit {
        if let wakeObserver { NSWorkspace.shared.notificationCenter.removeObserver(wakeObserver) }
    }

    // MARK: 用户动作

    /// Mini 条整行点击：未开始就开跑，专注中暂停，暂停中继续，休息中跳过。
    func toggle(now date: Date = .now) {
        now = date
        if engine.state.isPaused {
            resume(now: date)
            return
        }
        switch engine.state.phase {
        case .idle: start(now: date)
        case .working: pause(now: date)
        case .resting: skipBreak(now: date)
        }
    }

    func start(now date: Date = .now) { now = date; apply(engine.start(now: date), now: date) }
    func pause(now date: Date = .now) { now = date; apply(engine.pause(now: date), now: date) }
    func resume(now date: Date = .now) { now = date; apply(engine.resume(now: date), now: date) }
    func reset(now date: Date = .now) { now = date; apply(engine.reset(), now: date) }
    func skipBreak(now date: Date = .now) { now = date; apply(engine.skipBreak(now: date), now: date) }
    func postponeBreak(now date: Date = .now) { now = date; apply(engine.postponeBreak(now: date), now: date) }

    func updateSettings(_ settings: WorkSessionSettings, now date: Date = .now) {
        now = date
        let events = engine.updateSettings(settings)
        persist()
        syncBreakCard(now: date)
        onChange?()
        if !events.isEmpty { handle(events, now: date) }
    }

    // MARK: 心跳

    private func startTicker() {
        guard ticker == nil else { return }
        ticker = Timer.publish(every: 1, on: .main, in: .common)
            .autoconnect()
            .sink { [weak self] now in self?.tick(now: now) }
    }

    private func stopTicker() {
        ticker?.cancel()
        ticker = nil
    }

    /// 每秒调用一次；自检直接喂时间，不需要等真实计时器。
    func tick(now date: Date) {
        now = date
        let events = engine.tick(now: date)
        syncBreakCard(now: date)
        if !events.isEmpty { handle(events, now: date) }
    }

    private func apply(_ events: [WorkSessionEvent], now: Date) {
        guard !events.isEmpty else { return }
        handle(events, now: now)
    }

    private func handle(_ events: [WorkSessionEvent], now: Date) {
        for event in events {
            switch event {
            case .workFinished(let overdue):
                // 迟到太久说明人不在（睡眠、合盖）：只切状态，不响铃。
                if overdue <= WorkSessionState.quietOverdue { playChime(for: .resting) }
            case .breakFinished(let overdue):
                if overdue <= WorkSessionState.quietOverdue { playChime(for: .working) }
            case .started, .paused, .resumed, .reset, .skippedBreak, .postponed:
                break
            }
        }
        if engine.state.isActive, !engine.state.isPaused { startTicker() } else { stopTicker() }
        persist()
        syncBreakCard(now: now)
        onChange?()
    }

    // MARK: 副作用

    /// 工作结束播「下课铃」，休息结束播「上课铃」；合成失败时退回系统提示音。
    private func playChime(for phase: WorkSessionPhase) {
        guard playsSound else { return }
        let kind: SchoolBell.Kind = phase == .resting ? .classOver : .classStart
        let sound = SchoolBell.fileURL(for: kind).flatMap { NSSound(contentsOf: $0, byReference: true) }
            ?? Self.systemSound(named: phase == .resting ? "Glass" : "Ping")
        guard let sound else { return }
        sound.volume = 0.85
        activeSounds.append(sound)
        sound.play()
        if activeSounds.count > 4 { activeSounds.removeFirst() }
    }

    private static func systemSound(named name: String) -> NSSound? {
        let url = URL(fileURLWithPath: "/System/Library/Sounds/\(name).aiff")
        guard let sound = NSSound(contentsOf: url, byReference: true) else { return nil }
        sound.volume = 0.85
        return sound
    }

    private func syncBreakCard(now: Date) {
        guard showsBreakCard else { return }
        guard engine.state.phase == .resting else {
            breakCard.hide()
            cardModel = nil
            return
        }
        let model: BreakCardModel
        if let cardModel {
            model = cardModel
        } else {
            let slogan = BreakSloganBook.pick(now: now, avoiding: lastSloganText)
            lastSloganText = slogan.text
            model = BreakCardModel(
                workMinutes: engine.settings.workMinutes,
                remaining: engine.state.remaining(now: now, settings: engine.settings),
                canPostpone: engine.state.postponesUsed < 1,
                slogan: slogan,
                skip: { [weak self] in self?.skipBreak() },
                postpone: { [weak self] in self?.postponeBreak() },
                reroll: { [weak self] in self?.rerollSlogan() }
            )
            cardModel = model
        }
        model.workMinutes = engine.settings.workMinutes
        model.remaining = engine.state.remaining(now: now, settings: engine.settings)
        model.canPostpone = engine.state.postponesUsed < 1
        breakCard.show(model: model)
    }

    /// 「换一句」：同一轮休息里也避开刚看过的这句。
    private func rerollSlogan() {
        guard let cardModel else { return }
        lastSloganText = cardModel.slogan.text
        cardModel.slogan = BreakSloganBook.pick(now: now, avoiding: lastSloganText)
    }

    private func persist() {
        WorkSessionPersistence.save(
            WorkSessionPersistence.Snapshot(
                phase: engine.state.phase,
                deadline: engine.state.deadline,
                isPaused: engine.state.isPaused,
                pausedRemaining: engine.state.pausedRemaining,
                completedRounds: engine.state.completedRounds,
                postponesUsed: engine.state.postponesUsed,
                workMinutes: engine.settings.workMinutes,
                breakMinutes: engine.settings.breakMinutes
            ),
            defaults: defaults
        )
    }

    /// 退出应用时收掉卡片与计时器，不留下悬空窗口。
    func shutdown() {
        stopTicker()
        breakCard.hide()
        cardModel = nil
    }
}
