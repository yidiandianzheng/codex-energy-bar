import AppKit
import Combine

/// 统一管理专注心跳与可选的休息音乐。预览只使用动画窗口，不读写计时快照。
@MainActor
final class WorkSessionController {
    private(set) var engine: WorkSessionEngine
    /// 阶段或剩余时间变化时通知 EnergyStore 同步已发布状态。
    weak var breakAudio: RingAudio?
    var onChange: (() -> Void)?

    var state: WorkSessionState { engine.state }
    var settings: WorkSessionSettings { engine.settings }
    /// 最近一次心跳 / 动作的时间，用来在任意时刻算剩余时间。
    private(set) var now: Date

    var remainingText: String { engine.state.remainingText(now: now, settings: engine.settings) }

    private let defaults: UserDefaults
    private let showsBreakCard: Bool
    private var ticker: AnyCancellable?
    private var wakeObserver: NSObjectProtocol?
    private let breakCard = BreakReminderPanel()
    private var cardModel: BreakCardModel?
    /// 上一句标语，跨轮次也不重复同一句。
    private var lastSloganText: String?
    private var animationClosed = false
    private let fishPanel: FishBreakPanel
    private var waitingForDesktop = false
    private let isPresenting: @MainActor () -> Bool
    private var suppressBreak = false
    var restAnchor: (() -> CGRect?)?
    // 只在未作选择时跟随系统。右键勾选与到点实际展示使用同一个结果。
    var usesFishBreak: Bool {
        defaults.object(forKey: WorkSessionPersistence.fishEnabledKey) as? Bool
            ?? !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    }
    var danceTitle: String? { fishPanel.danceTitle }
    var fishBreakVisible: Bool { fishPanel.isVisible }
    var fishBreakPreview: Bool { fishPanel.isPreview }

    func toggleFishBreak() {
        animationClosed = false
        defaults.set(!usesFishBreak, forKey: WorkSessionPersistence.fishEnabledKey)
        fishPanel.hide()
        syncBreakCard(now: .now)
    }

    func previewFishBreak() {
        guard showsBreakCard, state.phase != .resting else { return }
        fishPanel.present(anchor: restAnchor?(), model: nil)
    }

    init(defaults: UserDefaults = .standard, now: Date = .now,
         showsBreakCard: Bool = true, isPresenting: @escaping @MainActor () -> Bool = { RestDisplay.isPresenting() }) {
        self.isPresenting = isPresenting
        self.defaults = defaults
        self.fishPanel = FishBreakPanel(defaults: defaults)
        self.showsBreakCard = showsBreakCard
        self.now = now
        if let stored = WorkSessionPersistence.load(defaults: defaults, now: now) {
            engine = WorkSessionEngine(settings: stored.settings, state: stored.state)
        } else {
            engine = WorkSessionEngine()
        }
        fishPanel.onCloseAnimation = { [weak self] in self?.animationClosed = true }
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
        // 只在到点后检查全屏展示，退出展示才开始计休息时长。
        if showsBreakCard, state.phase == .working, let deadline = state.deadline,
           date >= deadline, waitingForDesktop || date.timeIntervalSince(deadline) <= WorkSessionState.quietOverdue,
           isPresenting() {
            waitingForDesktop = true
            return
        }
        let events = engine.tick(now: date)
        if events.isEmpty { syncBreakCard(now: date) }
        else { handle(events, now: date) }
    }

    private func apply(_ events: [WorkSessionEvent], now: Date) {
        guard !events.isEmpty else { return }
        handle(events, now: now)
    }

    private func handle(_ events: [WorkSessionEvent], now: Date) {
        for event in events {
            switch event {
            case .workFinished(let overdue):
                animationClosed = false
                suppressBreak = !waitingForDesktop && overdue > WorkSessionState.quietOverdue
                if !suppressBreak && showsBreakCard {
                    breakAudio?.beginBreak(duration: settings.breakDuration)
                }
                fishPanel.hide()
            case .paused:
                breakAudio?.pauseBreak()
            case .resumed:
                break
            default:
                breakAudio?.stopBreak()
                suppressBreak = false
                fishPanel.hide()
            }
        }
        waitingForDesktop = false
        if engine.state.isActive, !engine.state.isPaused { startTicker() } else { stopTicker() }
        persist()
        syncBreakCard(now: now)
        onChange?()
    }

    // MARK: 副作用

    private func syncBreakCard(now: Date) {
        guard showsBreakCard else { return }
        guard engine.state.phase == .resting, !state.isPaused, !suppressBreak else {
            if !fishPanel.isPreview { fishPanel.hide() }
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
        breakAudio?.updateBreak(remaining: model.remaining)
        model.canPostpone = engine.state.postponesUsed < 1
        if usesFishBreak {
            if breakCard.isVisible { breakCard.hide() }
            guard !animationClosed else { return }
            fishPanel.update(model, anchor: restAnchor?(), completedRounds: state.completedRounds)
        } else {
            if fishPanel.isVisible { fishPanel.hide() }
            if !breakCard.isVisible { breakCard.show(model: model) }
        }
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
        fishPanel.hide()
        breakCard.hide()
        cardModel = nil
    }
}
