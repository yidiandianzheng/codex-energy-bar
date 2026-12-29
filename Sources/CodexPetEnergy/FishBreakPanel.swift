import AppKit
import SwiftUI

private final class RestWindow: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
    var dismiss: (() -> Void)?

    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown, event.keyCode == 53 {
            dismiss?()
            return
        }
        super.sendEvent(event)
    }
    override func cancelOperation(_ sender: Any?) { dismiss?() }
}

/// 只在工作到点时检查当前显示器。用窗口边界判断全屏，不读标题或图像。
@MainActor
enum RestDisplay {
    static var current: NSScreen? {
        NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main
    }

    static func isPresenting() -> Bool {
        let options = NSApp.currentSystemPresentationOptions
        if options.contains(.disableProcessSwitching) { return true }
        guard let screen = current, let main = NSScreen.screens.first,
              let front = NSWorkspace.shared.frontmostApplication,
              front.processIdentifier != ProcessInfo.processInfo.processIdentifier,
              let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
                as? [[String: Any]] else { return false }
        let target = CGRect(x: screen.frame.minX, y: main.frame.maxY - screen.frame.maxY,
                            width: screen.frame.width, height: screen.frame.height).insetBy(dx: 2, dy: 2)
        let windows = list.compactMap { item -> CGRect? in
            guard (item[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value == front.processIdentifier,
                  (item[kCGWindowLayer as String] as? NSNumber)?.intValue == 0,
                  let dict = item[kCGWindowBounds as String] as? NSDictionary else { return nil }
            return CGRect(dictionaryRepresentation: dict)
        }
        return RestPresentation.shouldWait(app: front.bundleIdentifier, target: target, windows: windows)
    }
}

@MainActor
final class FishBreakPanel {
    var onCloseAnimation: (() -> Void)?
    private var window: RestWindow?
    private var observation: NSObjectProtocol?
    private var stage: RestStage?
    var isVisible: Bool { window?.isVisible == true }
    private(set) var isPreview = false

    private let dances: BreakDanceDeck
    private let previewDances = BreakDanceDeck()
    var danceTitle: String? { stage?.art.danceStyle.title }
    private let deck: BreakDeck
    private let sample = BreakDeck()

    init(defaults: UserDefaults = .standard) {
        dances = BreakDanceDeck(defaults: defaults)
        deck = BreakDeck(defaults: defaults)
    }

    func present(anchor: CGRect?, model: BreakCardModel?, completedRounds: Int = 0) {
        guard let screen = RestDisplay.current else { return }
        hide()
        isPreview = model == nil
        let frame = screen.frame
        let panel = RestWindow(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel],
                               backing: .buffered, defer: false)
        panel.isReleasedWhenClosed = false
        panel.title = isPreview ? "随机预览休息动画" : "陪你休息"
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.isMovable = false
        panel.level = .statusBar
        panel.collectionBehavior = [.transient, .ignoresCycle, .moveToActiveSpace, .fullScreenAuxiliary]
        panel.setFrame(frame, display: false)
        let origin: CGPoint
        if let anchor, frame.contains(CGPoint(x: anchor.midX, y: anchor.midY)) {
            origin = CGPoint(x: anchor.midX - frame.minX, y: anchor.midY - frame.minY)
        } else {
            origin = CGPoint(x: frame.width - 36, y: frame.height / 2)
        }
        let view = RestStage(frame: CGRect(origin: .zero, size: frame.size))
        view.anchor = origin
        view.preview = isPreview
        view.art.danceStyle = (isPreview ? previewDances : dances).pick(
            round: isPreview ? nil : completedRounds)
        let library = BreakKnowledge.load()
        let activeDeck = isPreview ? sample : deck
        view.tip = activeDeck.pick(from: library, round: completedRounds, next: isPreview)
        view.nextTip = { activeDeck.pick(from: library, round: completedRounds, next: true) }
        view.minutes = model?.workMinutes ?? 45
        view.canDefer = model?.canPostpone ?? false
        view.remaining = model?.remaining ?? 14
        view.onSkip = model?.skip ?? { [weak self] in self?.hide() }
        view.onClose = { [weak self] in
            guard let self else { return }
            if !self.isPreview { self.onCloseAnimation?() }
            self.hide()
        }
        view.onDefer = model?.postpone
        panel.dismiss = view.onSkip
        panel.contentView = view
        window = panel
        stage = view
        panel.makeKeyAndOrderFront(nil)
        view.start()
        observation = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.hide() }
        }
    }

    func update(_ model: BreakCardModel, anchor: CGRect?, completedRounds: Int) {
        if isPreview || !isVisible {
            present(anchor: anchor, model: model, completedRounds: completedRounds)
        }
        stage?.remaining = model.remaining
        stage?.refresh()
    }

    func hide() {
        if let observation { NotificationCenter.default.removeObserver(observation) }
        observation = nil
        stage?.stop()
        window?.orderOut(nil)
        window?.contentView = nil
        window = nil
        stage = nil
        isPreview = false
    }
}

private final class RestAction: NSButton {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func draw(_ dirtyRect: NSRect) {
        let pill = NSBezierPath(roundedRect: bounds.insetBy(dx: 1, dy: 1),
                                xRadius: bounds.height/2, yRadius: bounds.height/2)
        NSColor.white.withAlphaComponent(isHighlighted ? 0.32 : 0.14).setFill()
        pill.fill()
        NSColor.white.withAlphaComponent(0.38).setStroke()
        pill.stroke()
        let text = NSAttributedString(string: title, attributes: [
            .font: NSFont.systemFont(ofSize: max(13, bounds.height * 0.34), weight: .medium),
            .foregroundColor: NSColor.white
        ])
        let size = text.size()
        text.draw(at: NSPoint(x: (bounds.width-size.width)/2, y: (bounds.height-size.height)/2))
    }
}

private final class RestStage: NSView {
    var anchor = CGPoint.zero
    var minutes = 45
    var remaining: TimeInterval = 14
    var preview = false
    var tip = BreakTip.fallback
    var nextTip: (() -> BreakTip)?
    private var evidence: NSView?
    private lazy var more = actionButton("换一条", #selector(anotherTip))
    private lazy var why = actionButton("看依据", #selector(toggleEvidence))
    var canDefer = false
    var onClose: (() -> Void)?
    private lazy var closeAnimation = actionButton("关闭动画", #selector(closeClicked))
    @objc private func closeClicked() { onClose?() }
    var onSkip: (() -> Void)?
    var onDefer: (() -> Void)?
    private var timer: Timer?
    private var started: TimeInterval = 0
    private var lastUpdate: TimeInterval = 0
    private var motion = FishBreakTiming(elapsed: 0, remaining: 14)
    private var clock = ""
    var art = FishBreakArt()
    private lazy var skip = actionButton("跳过休息   esc", #selector(skipClicked))
    private lazy var later = actionButton("5 分钟后提醒", #selector(laterClicked))

    @objc private func anotherTip() {
        closeEvidence()
        if let nextTip { tip = nextTip() }
        updateLabel()
        needsDisplay = true
    }

    private func closeEvidence() {
        guard let evidence else { return }
        evidence.removeFromSuperview()
        self.evidence = nil
        why.title = "看依据"
        why.setAccessibilityLabel(why.title)
    }

    @objc private func toggleEvidence() {
        if evidence != nil { closeEvidence(); return }
        let width = min(540, bounds.width * 0.84)
        let height = min(430, bounds.height * 0.58)
        let info = NSHostingView(rootView: ScrollView {
            LessonEvidence(tip: tip, links: false).padding(24)
        }.frame(width: width, height: height)
          .background(Color(nsColor: .windowBackgroundColor), in: RoundedRectangle(cornerRadius: 18)))
        info.frame = NSRect(x: bounds.midX - width / 2, y: bounds.midY - height / 2,
                            width: width, height: height)
        addSubview(info)
        evidence = info
        why.title = "收起依据"
        why.setAccessibilityLabel(why.title)
    }

    private var showsTip: Bool {
        motion.pose >= (preview ? 6 : 10) && motion.pose < 10.4 && !tip.sources.isEmpty
    }

    private func updateLabel() {
        let status = preview ? "休息动画预览" : "休息剩余 " + clock
        setAccessibilityLabel(showsTip ? status + "，" + tip.title + tip.detail : status)
    }

    @objc private func skipClicked() { onSkip?() }
    @objc private func laterClicked() { onDefer?() }

    private func actionButton(_ text: String, _ action: Selector) -> NSButton {
        let button = RestAction(title: text, target: self, action: action)
        button.isBordered = false
        button.setAccessibilityLabel(text)
        addSubview(button)
        return button
    }

    func start() {
        started = ProcessInfo.processInfo.systemUptime
        lastUpdate = started
        if preview {
            skip.title = "退出预览   esc"
            skip.setAccessibilityLabel(skip.title)
        }
        skip.keyEquivalent = "\u{1b}"
        let unit = max(0.73, min(bounds.height, bounds.width) / 1000)
        closeAnimation.frame = CGRect(x: bounds.maxX - 154 * unit, y: bounds.maxY - 52 - 46 * unit,
                                      width: 130 * unit, height: 46 * unit)
        closeAnimation.toolTip = preview ? "退出预览" : "仅收起本次动画，休息倒计时和音乐继续"
        let width = 181 * unit
        let y = max(8, bounds.height * 0.051 - 24 * unit)
        skip.frame = CGRect(x: bounds.midX + (canDefer ? 9 : -width/2), y: y, width: width, height: 50 * unit)
        later.frame = CGRect(x: bounds.midX - 9 - width, y: y, width: width, height: 50 * unit)
        // 让跳过和推迟始终停在原位，避免提示出现时误点。
        let gap = 12 * unit
        let small = min(137 * unit, (bounds.width - width * 2 - 18 - gap * 4) / 2)
        more.frame = CGRect(x: (canDefer ? later : skip).frame.minX - gap - small, y: y,
                            width: small, height: 50 * unit)
        why.frame = CGRect(x: skip.frame.maxX + gap, y: y, width: small, height: 50 * unit)
        refresh()
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    func refresh() {
        lastUpdate = ProcessInfo.processInfo.systemUptime
        animate()
    }

    private func animate() {
        let uptime = ProcessInfo.processInfo.systemUptime
        let elapsed = uptime - started
        let left = preview ? 14 - elapsed : remaining - (uptime - lastUpdate)
        if preview && left <= 0 { onSkip?(); return }
        motion = FishBreakTiming(elapsed: elapsed, remaining: left)
        let newText = WorkSessionClock.text(left)
        if clock != newText || more.isHidden == showsTip {
            clock = newText
            updateLabel()
        }
        more.isHidden = !showsTip
        why.isHidden = !showsTip
        if !showsTip { closeEvidence() }
        // 入场时让鼠标继续操作原窗口，变暗后再接管按钮。Esc 全程有效。
        if motion.pose >= 2, window?.ignoresMouseEvents == true { window?.makeKey() }
        window?.ignoresMouseEvents = motion.pose < 2
        skip.isHidden = motion.pose < 2
        closeAnimation.isHidden = skip.isHidden
        later.isHidden = skip.isHidden || !canDefer
        needsDisplay = true
        if motion.quiet && !preview && !art.danceStyle.bird {
            stop()
        } else if timer == nil {
            let timer = Timer(timeInterval: 1.0 / 30, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.animate() }
            }
            self.timer = timer
            RunLoop.main.add(timer, forMode: .common)
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        NSGraphicsContext.current?.cgContext.clear(bounds)
        let caption = preview ? "14 秒预览  ·  不影响计时" : "已专注 \(minutes) 分钟"
        art.draw(in: bounds, origin: anchor, time: motion.pose, motion: art.danceStyle.bird ? ProcessInfo.processInfo.systemUptime - started : motion.pose,
                 caption: caption, clock: clock, tip: tip, preview: preview)
    }
}
