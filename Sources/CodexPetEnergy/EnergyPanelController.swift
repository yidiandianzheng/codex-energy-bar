import AppKit
import Combine
import QuartzCore
import SwiftUI

@MainActor
final class EnergyPanelController: NSObject, NSWindowDelegate {
    private enum PositionKeys {
        static let x = "codex-energy-panel-position-x"
        static let y = "codex-energy-panel-position-y"
    }

    /// 侧边条单独一套位置键：横条的位置完全不受影响。
    /// `topY` 记录窗口上边缘，重启时用 `topY - height` 换算回 origin.y，
    /// 这样即使行数变化，竖条的上边缘也不会漂。
    private enum RailKeys {
        static let edge = "energy-rail-edge"
        static let topY = "energy-rail-top-y"
        static let x = "energy-rail-x"
    }

    private enum RailEdge: String {
        case left
        case right
    }

    private let store: EnergyStore
    private var aboutWindow: NSWindow?
    private let retestVideo: () -> Void
    private let refreshData: () -> Void
    private let refreshBalances: () -> Void
    private let panel: EnergyFloatingPanel
    private var statusItem: NSStatusItem?
    private var modeObserver: AnyCancellable?

    /// 只在自测切页的一瞬间为 true（见 `rcTestSetPage`）；生产路径恒为 false。
    private var rcTestQuietPageSwitch = false
    private var compactAccountsObserver: AnyCancellable?
    /// 面板可见性监听：隐藏 / 离屏就停系统页采样，回到屏上再恢复。
    private var visibilityObservers: [NSObjectProtocol] = []
    private var displayedMode: EnergyPanelMode = .compact
    private var displayedForm: CompactPanelForm
    private var suppressAnimations = false
    private var snapshotPath: String?
    private var refreshHostedContent: (() -> Void)?
    private var compactOrigin: CGPoint?
    private var lastCompactAccountCount = 0
    /// 竖条视频区上一次占用的平台行数；行数不变就不重排窗口。

    init(store: EnergyStore, retestVideo: @escaping () -> Void = {}, refreshBalances: @escaping () -> Void, refreshData: @escaping () -> Void) {
        self.retestVideo = retestVideo
        self.store = store
        self.refreshData = refreshData
        self.refreshBalances = refreshBalances
        displayedForm = store.panelForm
        panel = EnergyFloatingPanel(
            contentRect: CGRect(origin: .zero, size: EnergyPanelLayout.size(
                for: .compact,
                accounts: EnergyPanelLayout.visibleAccountCount(for: store.compactBalanceReadings.count)
            )),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        super.init()

        let contentView = PanelContentView(
            rootView: EnergyPanelView(
                store: store,
                refresh: refreshData,
                showMore: { [weak self] in self?.showMore() },
                railScreenHeight: { [weak self] in
                    (self?.panel.screen ?? NSScreen.main)?.visibleFrame.height ?? 0
                },
                railSizeDidChange: { [weak self] in
                    guard let self, self.store.mode == .compact, self.store.panelForm == .rail,
                          !self.rcTestQuietPageSwitch else { return }
                    self.resizeRail()
                }
            ),
            menuProvider: { [weak self] in self?.makeMenu() ?? NSMenu() },
            dragDidEnd: { [weak self] in self?.saveDraggedPosition() },
            isCompact: { [weak store] in store?.mode == .compact },
            isRail: { [weak store] in store?.mode == .compact && store?.panelForm == .rail },
            activateCompactTarget: { [weak store] in store?.activate($0) }
        )
        panel.contentView = contentView
        store.showNightWatchModes = { [weak self] in
            guard let self, let view = self.panel.contentView else { return }
            let offset = EnergyPanelLayout.railStatusHeight
            let point = CGPoint(x: EnergyPanelLayout.railContentInset,
                                y: view.isFlipped ? view.bounds.maxY - offset : view.bounds.minY + offset)
            PanelMenuPresenter.popUpAt(self.makeNightWatchModeMenu(), point, view)
        }
        // 右键 / Control+左键改由窗口层判定：事件对象在手，不必再在 hitTest 里猜 currentEvent。
        // 不命中时返回 false，窗口原样下发，左键点击 / 拖动 / hover 行为一字未改。
        panel.interceptMenuTrigger = { [weak contentView] event in
            contentView?.handleMenuTrigger(event) ?? false
        }
        refreshHostedContent = { [weak contentView] in contentView?.refreshHostedContent() }
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = true
        panel.level = .floating
        panel.hidesOnDeactivate = false
        panel.isMovable = false
        panel.isMovableByWindowBackground = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.isReleasedWhenClosed = false
        panel.title = "算力环"

        modeObserver = store.$mode
            .dropFirst()
            .sink { [weak self] mode in
                guard let self else { return }
                // 自测「静默切页」期间由 rcTestSetPage 自己算尺寸，不进 resize(for:)：
                // 那里有 orderFrontRegardless + makeKey，而 makeKey 会让本进程变成活动应用（本机实测：
                // 解锁会话下 store.setMode 一发下去 active 就翻成 true）。
                // 生产代码永远不会把这个标记置 true，生产行为与改动前一字不差。
                if self.rcTestQuietPageSwitch { return }
                self.resize(for: mode)
                if mode == .balance { self.refreshBalancesIfStale() }
            }
        // The optional status rows (focus / pricing / countdown) share one fixed
        // 20pt strip, so toggling them no longer changes the window height.
        // Accounts appear/disappear from the compact bar when clients start or
        // quit (or auto-hide is toggled): the window must follow the visible
        // row count, otherwise it keeps a stale height and clips or pads.
        compactAccountsObserver = Publishers.CombineLatest(store.$hiddenBalanceIDs, store.$balances)
            .dropFirst()
            // Published emits before the stored value changes; calculate after both updates settle.
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _, _ in
                guard let self else { return }
                let newCount = self.store.compactBalanceReadings.count
                let oldCount = self.lastCompactAccountCount
                self.lastCompactAccountCount = newCount
                // The rail observes its rendered size, including changes caused only by reordering.
                if self.store.mode == .compact, self.store.panelForm == .rail { return }
                let oldRows = EnergyPanelLayout.accountRows(for: oldCount)
                let newRows = EnergyPanelLayout.accountRows(for: newCount)
                guard oldRows != newRows else { return }
                if self.store.mode != .compact, let origin = self.compactOrigin {
                    let scale = CompactPanelSize.load().scale
                    let delta = CGFloat(oldRows - newRows) * EnergyPanelLayout.compactAccountRowHeight * scale
                    self.compactOrigin = CGPoint(x: origin.x, y: origin.y + delta)
                }
                self.resize(for: self.store.mode)
            }
        panel.collapse = { [weak store] in store?.setCompactMode() }
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = NSImage(systemSymbolName: "gauge.with.dots.needle.50percent", accessibilityDescription: "算力环")
        item.button?.target = self
        item.button?.action = #selector(toggleVisibility)
        // 默认只有左键会发送 action，右键必须显式订阅，否则点图标右键永远没反应。
        item.button?.sendAction(on: [.leftMouseUp, .rightMouseDown])
        statusItem = item
        lastCompactAccountCount = store.compactBalanceReadings.count
        observePanelVisibility()
        showInitialPanel()
    }

    deinit {
        let center = NotificationCenter.default
        visibilityObservers.forEach { center.removeObserver($0) }
    }

    /// 系统页只在面板真的看得见时采样。AppKit 没有「窗口上 / 下屏」通知
    /// （`NSWindow.didOrderOnScreenNotification` 并不存在），所以用遮挡状态、
    /// 关闭通知和 App 隐藏 / 显示兜住全部入口，自己的显示与隐藏调用点再显式上报一次。
    private func observePanelVisibility() {
        let center = NotificationCenter.default
        func watch(_ name: NSNotification.Name, object: Any?) {
            visibilityObservers.append(center.addObserver(forName: name, object: object, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    self.store.setSystemPageVisible(self.isPanelReadable)
                }
            })
        }
        watch(NSWindow.didChangeOcclusionStateNotification, object: panel)
        watch(NSWindow.willCloseNotification, object: panel)
        watch(NSApplication.didHideNotification, object: nil)
        watch(NSApplication.didUnhideNotification, object: nil)
    }

    /// 面板此刻值不值得继续采样：在屏上、未被完全遮挡、App 没有整体隐藏。
    private var isPanelReadable: Bool {
        panel.isVisible && panel.occlusionState.contains(.visible) && !NSApp.isHidden
    }

    /// 隐藏入口统一走这里：离开屏幕就立刻停掉系统页采样。
    private func hidePanelAndStopSampling() {
        panel.orderOut(nil)
        store.setSystemPageVisible(false)
    }

    /// 显示入口统一上报一次：`setSystemPageVisible` 只在状态真的变化时才动采样器。
    private func reportPanelVisibility() {
        store.setSystemPageVisible(isPanelReadable)
    }

    private func saveDraggedPosition() {
        if store.mode == .compact, store.panelForm == .rail {
            saveDraggedRailPosition()
            return
        }
        // 横条的位置始终按横条高度换算，即使当前形态是竖条也不能被带偏。
        let compactSize = barCompactSize()
        let origin: CGPoint
        if store.mode == .compact {
            origin = panel.frame.origin
        } else {
            origin = CGPoint(
                x: panel.frame.minX,
                y: panel.frame.maxY - compactSize.height
            )
        }
        compactOrigin = origin
        UserDefaults.standard.set(origin.x, forKey: PositionKeys.x)
        UserDefaults.standard.set(origin.y, forKey: PositionKeys.y)
    }

    private func showInitialPanel() {
        if store.panelForm == .rail {
            let size = railSize()
            setFrameKeepingVisible(storedRailFrame(size: size) ?? defaultRailFrame(size: size))
            compactOrigin = panel.frame.origin
            panel.orderFrontRegardless()
            return
        }
        let size = panelSize(for: .compact)
        let frame: CGRect
        if UserDefaults.standard.object(forKey: PositionKeys.x) != nil,
           UserDefaults.standard.object(forKey: PositionKeys.y) != nil {
            frame = CGRect(
                x: UserDefaults.standard.double(forKey: PositionKeys.x),
                y: UserDefaults.standard.double(forKey: PositionKeys.y),
                width: size.width,
                height: size.height
            )
        } else if let screen = NSScreen.main {
            let visible = screen.visibleFrame
            frame = CGRect(
                x: visible.maxX - size.width - 20,
                y: visible.maxY - size.height - 20,
                width: size.width,
                height: size.height
            )
        } else {
            frame = CGRect(origin: .zero, size: size)
        }
        setFrameKeepingVisible(frame)
        compactOrigin = panel.frame.origin
        panel.orderFrontRegardless()
    }

    /// Opening the balance page should show fresh numbers, but repeated mode
    /// switches must not hammer the sources.
    private func refreshBalancesIfStale() {
        guard !store.isRefreshingBalances else { return }
        if let last = store.lastBalanceUpdate, Date().timeIntervalSince(last) < 60 { return }
        refreshBalances()
    }

    private func resize(for mode: EnergyPanelMode) {
        if mode == .compact, store.panelForm == .rail {
            resizeRail()
            return
        }
        let size = panelSize(for: mode)
        let current = panel.frame
        if mode != .compact, displayedMode == .compact {
            compactOrigin = current.origin
        }
        let targetOrigin: CGPoint
        if mode == .compact, displayedMode != .compact, let compactOrigin {
            targetOrigin = compactOrigin
        } else {
            targetOrigin = CGPoint(x: current.minX, y: current.maxY - size.height)
        }
        let proposed = CGRect(origin: targetOrigin, size: size)
        let visible = (panel.screen ?? NSScreen.main)?.visibleFrame ?? proposed
        let target = PanelFrameLayout.clamped(proposed, to: visible)

        displayedMode = mode
        if mode == .compact { displayedForm = .bar }
        guard current.size != target.size || current.origin != target.origin else { return }
        if mode == .compact {
            compactOrigin = target.origin
        }
        if suppressAnimations || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            panel.setFrame(target, display: true)
        } else {
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.28
                context.timingFunction = CAMediaTimingFunction(controlPoints: 0.22, 0.8, 0.2, 1)
                panel.animator().setFrame(target, display: true)
            } completionHandler: { [weak self] in self?.panel.invalidateShadow() }
        }
        panel.orderFrontRegardless()
        if mode != .compact {
            panel.makeKey()
            reportPanelVisibility()
        }
    }

    private func setFrameKeepingVisible(_ proposed: CGRect) {
        let visible = (panel.screen ?? NSScreen.main)?.visibleFrame ?? proposed
        panel.setFrame(PanelFrameLayout.clamped(proposed, to: visible), display: true)
    }

    private func panelSize(for mode: EnergyPanelMode) -> CGSize {
        if mode == .compact, store.panelForm == .rail { return railSize() }
        return EnergyPanelLayout.size(
            for: mode,
            accounts: EnergyPanelLayout.visibleAccountCount(for: store.compactBalanceReadings.count)
        )
    }

    /// 横条尺寸单独保留一份，供位置换算使用；不受当前形态影响。
    private func barCompactSize() -> CGSize {
        EnergyPanelLayout.size(
            for: .compact,
            accounts: EnergyPanelLayout.visibleAccountCount(for: store.compactBalanceReadings.count)
        )
    }

    private func railSize() -> CGSize {
        store.railLayout(screenHeight: (panel.screen ?? NSScreen.main)?.visibleFrame.height ?? 0).size
    }

    /// 竖条换尺寸时固定上边缘，并停在可见范围内；贴边状态继续保持。
    private func resizeRail() {
        let size = railSize()
        let current = panel.frame
        let visible = (panel.screen ?? NSScreen.main)?.visibleFrame
        let wasRail = displayedMode == .compact && displayedForm == .rail
        var origin: CGPoint
        if wasRail {
            origin = CGPoint(x: current.minX, y: current.maxY - size.height)
            if let visible, let edge = storedRailEdge {
                origin.x = edge == .left ? visible.minX : visible.maxX - size.width
            }
        } else {
            // 从横条或展开页切过来：右边缘与上边缘保持不动，避免跳位。
            origin = CGPoint(x: current.maxX - size.width, y: current.maxY - size.height)
        }
        let proposed = CGRect(origin: origin, size: size)
        let target = visible.map { PanelFrameLayout.clamped(proposed, to: $0) } ?? proposed
        persistRailPosition(target)

        displayedMode = .compact
        displayedForm = .rail
        guard current.size != target.size || current.origin != target.origin else { return }
        if suppressAnimations || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            panel.setFrame(target, display: true)
        } else {
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.28
                context.timingFunction = CAMediaTimingFunction(controlPoints: 0.22, 0.8, 0.2, 1)
                panel.animator().setFrame(target, display: true)
            } completionHandler: { [weak self] in self?.panel.invalidateShadow() }
        }
        panel.orderFrontRegardless()
        // 竖条仍是 compact：不调用 makeKey，不抢焦点。
    }

    /// 横条保存的位置；没有保存过时返回 nil。
    private func storedBarOrigin() -> CGPoint? {
        let defaults = UserDefaults.standard
        guard defaults.object(forKey: PositionKeys.x) != nil,
              defaults.object(forKey: PositionKeys.y) != nil else { return nil }
        return CGPoint(x: defaults.double(forKey: PositionKeys.x),
                       y: defaults.double(forKey: PositionKeys.y))
    }

    private var storedRailEdge: RailEdge? {
        UserDefaults.standard.string(forKey: RailKeys.edge).flatMap(RailEdge.init(rawValue:))
    }

    /// 重启后按保存的上边缘换算 origin.y，保证上边缘不会随高度漂移。
    private func storedRailFrame(size: CGSize) -> CGRect? {
        let defaults = UserDefaults.standard
        guard defaults.object(forKey: RailKeys.topY) != nil else { return nil }
        let top = defaults.double(forKey: RailKeys.topY)
        let visible = (panel.screen ?? NSScreen.main)?.visibleFrame
        let x: CGFloat
        switch storedRailEdge {
        case .left:
            x = visible?.minX ?? CGFloat(defaults.double(forKey: RailKeys.x))
        case .right:
            x = (visible?.maxX ?? size.width) - size.width
        case nil:
            if defaults.object(forKey: RailKeys.x) != nil {
                x = CGFloat(defaults.double(forKey: RailKeys.x))
            } else if let visible {
                x = visible.maxX - size.width
            } else {
                x = 0
            }
        }
        return CGRect(x: x, y: top - size.height, width: size.width, height: size.height)
    }

    private func defaultRailFrame(size: CGSize) -> CGRect {
        guard let visible = (panel.screen ?? NSScreen.main)?.visibleFrame else {
            return CGRect(origin: .zero, size: size)
        }
        return CGRect(x: visible.maxX - size.width, y: visible.maxY - size.height - 20,
                      width: size.width, height: size.height)
    }

    /// 记录竖条的上边缘与横向位置；不改变贴边状态，也不触发吸附。
    private func persistRailPosition(_ frame: CGRect) {
        let defaults = UserDefaults.standard
        defaults.set(frame.maxY, forKey: RailKeys.topY)
        defaults.set(frame.minX, forKey: RailKeys.x)
    }

    /// 拖动结束：距左右边缘 24 pt 内吸附贴边并记住方向，否则保留自由位置。
    private func saveDraggedRailPosition() {
        let defaults = UserDefaults.standard
        let visible = (panel.screen ?? NSScreen.main)?.visibleFrame
        var frame = panel.frame
        var edge: RailEdge?
        if let visible {
            if frame.minX - visible.minX <= EnergyPanelLayout.railSnapDistance {
                edge = .left
                frame.origin.x = visible.minX
            } else if visible.maxX - frame.maxX <= EnergyPanelLayout.railSnapDistance {
                edge = .right
                frame.origin.x = visible.maxX - frame.width
            }
            if frame != panel.frame {
                panel.setFrame(PanelFrameLayout.clamped(frame, to: visible), display: true)
                frame = panel.frame
            }
        }
        if let edge {
            defaults.set(edge.rawValue, forKey: RailKeys.edge)
        } else {
            defaults.removeObject(forKey: RailKeys.edge)
        }
        defaults.set(frame.maxY, forKey: RailKeys.topY)
        defaults.set(frame.minX, forKey: RailKeys.x)
    }

    func control(_ request: EnergyCLIRequest) -> [String: Any] {
        var transaction = Transaction()
        transaction.disablesAnimations = true
        return withTransaction(transaction) { applyControl(request) }
    }

    private func applyControl(_ request: EnergyCLIRequest) -> [String: Any] {
        suppressAnimations = true
        defer { suppressAnimations = false }
        // `status` / 菜单里的开关都报内存值，而磁盘是唯一可信来源：进任何一条 CLI /
        // HTTP / MCP 命令前先对齐一次，报告出来的策略就不会和磁盘偏好分叉。
        store.syncAutoHideFromDefaults()
        var exportPath: String?
        switch request.command {
        case "status": break
        case "night-watch":
            switch request.value {
            case "mode-dark": store.setNightWatchMode(.dark)
            case "mode-visible": store.setNightWatchMode(.visible)
            case "on": if !store.isNightWatchActive { store.toggleNightWatch() }
            case "off": if store.isNightWatchActive { store.stopNightWatch() }
            case "restore": store.recoverDisplayBrightness()
            default: return ["ok": false, "error": "无效待命操作"]
            }

        case "focus":
            switch request.value {
            case "start": store.startFocus()
            case "pause": store.pauseFocus()
            case "resume": store.resumeFocus()
            case "skip": store.skipFocusBreak()
            case "postpone": store.postponeFocusBreak()
            case "reset": store.resetFocus()
            default: return ["ok": false, "error": "无效专注操作"]
            }

        case "show":
            guard let mode = EnergyPanelMode(rawValue: request.value ?? "") else {
                return ["ok": false, "error": "无效页面"]
            }
            store.setMode(mode)
            panel.orderFrontRegardless()
            if mode != .compact { panel.makeKey() }
            reportPanelVisibility()
        case "hide": hidePanelAndStopSampling()
        case "size":
            guard let size = CompactPanelSize(rawValue: request.value ?? "") else {
                return ["ok": false, "error": "无效尺寸"]
            }
            size.save()
            resize(for: store.mode)
            saveDraggedPosition()
        case "form":
            guard let form = CompactPanelForm(rawValue: request.value ?? "") else {
                return ["ok": false, "error": "无效形态"]
            }
            store.setPanelForm(form)
            applyPanelFormChange()
        case "move":
            guard let x = request.x, let y = request.y else { return ["ok": false, "error": "缺少坐标"] }
            setFrameKeepingVisible(CGRect(origin: CGPoint(x: x, y: y), size: panel.frame.size))
            saveDraggedPosition()
        case "refresh": refreshData()
        case "export":
            guard let format = request.value, ["json", "csv"].contains(format),
                  let path = store.exportInsights(format) else {
                return ["ok": false, "error": "导出失败，请检查本机目录权限"]
            }
            exportPath = path
        case "snapshot":
            break
        case "advise", "quota", "forecast", "days", "usage", "video":
            // 只读命令：不动面板、不触发刷新，直接走共用的响应构造器。
            return readOnlyResponse(request)
        default: return ["ok": false, "error": "未知命令"]
        }
        if request.command != "status" {
            refreshHostedContent?()
            NSApp.updateWindows()
            panel.displayIfNeeded()
            CATransaction.flush()
        }
        if request.command == "snapshot" {
            panel.contentView?.layoutSubtreeIfNeeded()
            panel.displayIfNeeded()
            snapshotPath = renderPanelSnapshot()
        }
        let frame = panel.frame
        let now = Date()
        let quota: [[String: Any]] = store.quotaLimits.map { reading in
            var item: [String: Any] = ["title": reading.title]
            item["remainingPercent"] = reading.remainingPercent.map { $0 as Any } ?? NSNull()
            return item
        }
        let balances: [[String: Any]] = store.allBalanceReadings.map { reading in
            var item: [String: Any] = ["id": reading.id, "title": reading.title]
            // `hidden` means "left out of the compact Mini bar right now", not
            // "unavailable everywhere": the balance page still lists it.
            item["hidden"] = store.hiddenBalanceIDs.contains(reading.id)
            switch reading.state {
            case .ok:
                item["state"] = "ok"
                item["value"] = [reading.unitPrefix, reading.valueText, reading.unitSuffix].compactMap { $0 }.joined()
                item["caption"] = reading.caption ?? ""
                item["detail"] = reading.detail ?? ""
            case .loading:
                item["state"] = "loading"
            case .unconfigured(let message):
                item["state"] = "unconfigured"
                item["message"] = message
            case .failed(let message):
                item["state"] = "failed"
                item["message"] = message
            case .stale(let message):
                item["state"] = "stale"
                item["value"] = [reading.unitPrefix, reading.valueText, reading.unitSuffix].compactMap { $0 }.joined()
                item["message"] = message
            }
            item["lastSuccessAt"] = reading.updatedAt.map { $0.timeIntervalSince1970 as Any } ?? NSNull()
            item["lastAttemptAt"] = reading.lastAttemptAt.map { $0.timeIntervalSince1970 as Any } ?? NSNull()
            if reading.id == BalanceProvider.grokbot.id {
                item["nextResetAt"] = reading.billingCycleEnd.map { $0.timeIntervalSince1970 as Any } ?? NSNull()
                item["resetObservation"] = reading.resetStatusText.map { $0 as Any } ?? NSNull()
                item["refreshIntervalSeconds"] = 300
                item["extraResetProbability"] = NSNull()
            }
            return item
        }
        let radar: [String: Any] = [
            "summary": store.radarSnapshot?.compactText(now: now) ?? "暂无数据",
            "fresh": store.radarSnapshot?.primaryIsFresh(now: now) ?? false,
            "probabilityFresh": store.radarSnapshot?.forecastIsFresh(now: now) ?? false,
            "probabilityTitle": store.radarSnapshot?.probabilityTitle(now: now) ?? "unknown",
            "probability": store.radarSnapshot?.probability(now: now).map { $0 as Any } ?? NSNull(),
            "probabilitySource": store.radarSnapshot?.probabilitySourceName(now: now) ?? "unknown",
            "officialConfirmed": false,
            "sourceAnnouncement": store.radarSnapshot?.countdownTarget(now: now) != nil,
            "averaged": store.radarSnapshot?.isAveraged(now: now) ?? false,
            // The source's committed-window signal is its displayed headline;
            // the 24h/48h cadence values remain separately attributed.
            "commitmentProbability": store.radarSnapshot?.commitmentProbability(now: now).map { $0 as Any } ?? NSNull(),
            "commitmentWindow": store.radarSnapshot?.commitmentWindowDescription(now: now).map { $0 as Any } ?? NSNull(),
            "codexResetsProbability": store.radarSnapshot?.announcementProbability(now: now).map { $0 as Any } ?? NSNull(),
            "codexResetProbability": store.radarSnapshot?.referenceProbability(now: now).map { $0 as Any } ?? NSNull(),
            "codexResetPace48h": store.radarSnapshot?.referenceProbability48h(now: now).map { $0 as Any } ?? NSNull(),
            "codexResetsURL": ResetRadarSources.primaryURL.absoluteString,
            "codexResetURL": ResetReferenceForecast.pageURL.absoluteString,
            "errors": store.radarSnapshot?.errors ?? []
        ]
        let versionInfo = AppVersionInfo.current
        let headroomValue: Any = ReadOnlyPayloads.headroomJSON(store.insights.headroom) ?? NSNull()
        let news: [String: Any] = [
            "count": store.newsSnapshot?.items.count ?? 0,
            "checkedAt": store.newsSnapshot.map { $0.checkedAt.timeIntervalSince1970 as Any } ?? NSNull(),
            "failures": store.newsSnapshot?.failures ?? []
        ]
        var result: [String: Any] = [
            "ok": true, "schemaVersion": 1,
            "build": versionInfo.isPackaged ? versionInfo.buildNumber : "development",
            "version": versionInfo.shortVersion,
            "buildDate": versionInfo.buildDateText.map { $0 as Any } ?? NSNull(),
            "mode": store.mode.rawValue, "form": store.panelForm.rawValue,
            "selectedAccount": store.selectedAccountID, "visible": panel.isVisible,
            "lastIntelMode": store.lastIntelMode.rawValue,
            "sizeLevel": CompactPanelSize.load().rawValue,
            "autoHideInactiveAccounts": store.autoHideInactiveAccounts,
            "nightWatch": [
                "standbyMode": store.nightWatchMode.rawValue,
                "displaySleepFailed": store.nightWatchDisplaySleepFailed,
                "displaySleepTimedOut": store.nightWatchDisplaySleepTimedOut,
                "displaySleepPending": store.nightWatchDisplaySleepPending,
                "screens": store.nightWatchDisplayStatuses.map { ["id": $0.id, "name": $0.name, "method": $0.method, "state": $0.state, "message": $0.message] },
                "pendingBrightnessRecovery": store.pendingBrightnessRecovery,
                "recoveryShortcutAvailable": store.recoveryShortcutAvailable,
                "active": store.isNightWatchActive,
                "startedAt": store.nightWatchStartedAt.map { $0.timeIntervalSince1970 as Any } ?? NSNull(),
                "autoStoppedAt": store.nightWatchAutoStoppedAt.map { $0.timeIntervalSince1970 as Any } ?? NSNull(),
                "autoStopPercent": store.nightWatchAutoStopPercent.map { $0 as Any } ?? NSNull(),
                "notice": store.nightWatchNoticeText.map { $0 as Any } ?? NSNull(),
            ],
            "frame": ["x": frame.minX, "y": frame.minY, "width": frame.width, "height": frame.height],
            "coordinateSystem": "macOS screen points, primary screen bottom-left origin",
            "countdownRowVisible": store.showsResetCountdown,
            "focus": [
                "phase": store.focusState.phase.rawValue,
                "paused": store.focusState.isPaused,
                "remainingSeconds": Int(store.focusState.remaining(now: now, settings: store.focusSettings).rounded()),
                "workMinutes": store.focusSettings.workMinutes,
                "breakMinutes": store.focusSettings.breakMinutes,
                "completedRounds": store.focusState.completedRounds,
                "postponesUsed": store.focusState.postponesUsed,
                "rowVisible": store.showsFocusRow,
            ],
            "refreshing": store.currentPageIsRefreshing,
            "radar": radar,
            "news": news,
            "insights": [
                "generatedAt": store.insights.generatedAt == .distantPast
                    ? NSNull() : store.insights.generatedAt.timeIntervalSince1970 as Any,
                "dayCount": store.insights.dayCount,
                "todayTokens": store.insights.todayTokens,
                "forecastCount": store.insights.forecasts.count,
                "beforeResetCount": store.insights.beforeResetCount,
                "headroom": headroomValue,
                // 与 energyctl advise 同源的精简版（不含 accounts 明细），
                // 老字段一个都没动，脚本可以按需选读。
                "advice": ReadOnlyPayloads.adviceSummary(insights: store.insights,
                                                         advice: store.balanceAdvice,
                                                         readings: store.allBalanceReadings,
                                                         now: now),
                "comparableAccountCount": store.insights.metrics.values.filter { $0.isCrossAccountComparable }.count,
                "recentAlerts": store.insights.alerts.map { ["window": $0.windowKey, "level": $0.level, "usedPercent": $0.usedPercent] },
            ],
            "quota": quota,
            "balances": balances,
            // status 只放视频算力的精简摘要；完整数组走 `energyctl video` / `/video` / MCP。
            "videoCompute": ReadOnlyPayloads.videoSummary(store.videoCompute, now: now),
            "advice": [
                "headline": store.balanceAdvice.headline,
                "detail": store.balanceAdvice.detail,
                "compact": store.balanceAdvice.compactText,
                "recommended": store.balanceAdvice.recommendedID.map { $0 as Any } ?? NSNull(),
                "levels": store.balanceAdvice.levels.mapValues { $0.title },
            ]
        ]
        if request.command == "refresh" { result["refreshRequested"] = true }
        if let exportPath { result["exportPath"] = exportPath; result["exportFormat"] = request.value ?? "" }
        if let snapshotPath { result["snapshot"] = snapshotPath }
        return result
    }

    /// 只读命令的统一出口：CLI、HTTP API、MCP 拿到的都是这一份 JSON。
    private func readOnlyResponse(_ request: EnergyCLIRequest) -> [String: Any] {
        let now = Date()
        let insights = store.insights
        let readings = store.allBalanceReadings
        switch request.command {
        case "advise":
            return ReadOnlyPayloads.advice(insights: insights, advice: store.balanceAdvice,
                                           readings: readings, now: now)
        case "quota":
            return ReadOnlyPayloads.quota(insights: insights, readings: readings, now: now)
        case "forecast":
            return ReadOnlyPayloads.forecast(insights: insights)
        case "video":
            return ReadOnlyPayloads.video(store.videoCompute, now: now)
        case "days":
            return ReadOnlyPayloads.days(insights: insights, requested: Int(request.value ?? "") ?? 30)
        case "usage":
            guard let format = request.value,
                  let payload = ReadOnlyPayloads.usagePayload(insights: insights, format: format) else {
                return ["ok": false, "error": "用法：usage json|csv"]
            }
            return payload
        default:
            return ["ok": false, "error": "未知命令"]
        }
    }

    private func renderPanelSnapshot() -> String? {
        guard let view = panel.contentView else { return nil }
        guard let representation = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return nil }
        view.cacheDisplay(in: view.bounds, to: representation)
        guard let data = representation.representation(using: .png, properties: [:]) else { return nil }
        let directory = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("CodexPetEnergy", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appendingPathComponent("panel-snapshot.png")
        do {
            try data.write(to: url)
            return url.path
        } catch {
            return nil
        }
    }

    private func makeMenu() -> NSMenu {
        let menu = NSMenu()
        // 菜单勾选态来自内存，磁盘才是唯一可信来源：出菜单前对齐一次，
        // 免得外部改过偏好后勾选和实际行为对不上（相等时这里是一次空操作）。
        store.syncAutoHideFromDefaults()
        let quotaItem = item("打开账户页", action: #selector(showQuota))
        quotaItem.isEnabled = store.mode != .quota
        menu.addItem(quotaItem)
        let balanceItem = item("打开总览页", action: #selector(showBalance))
        balanceItem.isEnabled = store.mode != .balance
        menu.addItem(balanceItem)
        // 面板没显示时这一项永远可用：打开就是要让它显示出来并开始采样。
        let systemItem = item("打开系统监测", action: #selector(showSystem))
        systemItem.isEnabled = store.mode != .system || !panel.isVisible
        menu.addItem(systemItem)
        let projectsItem = item("打开今日用量", action: #selector(showProjects))
        projectsItem.isEnabled = store.mode != .projects
        menu.addItem(projectsItem)
        let radarItem = item("打开重置雷达", action: #selector(showRadar))
        radarItem.isEnabled = store.mode != .radar
        menu.addItem(radarItem)
        let leaderboardItem = item("打开模型榜", action: #selector(showLeaderboard))
        leaderboardItem.isEnabled = store.mode != .leaderboard
        menu.addItem(leaderboardItem)
        let newsItem = item("打开资讯", action: #selector(showNews))
        newsItem.isEnabled = store.mode != .news
        menu.addItem(newsItem)
        let pricingItem = item("打开省钱灯", action: #selector(showPricing))
        pricingItem.isEnabled = store.mode != .pricing
        menu.addItem(pricingItem)
        menu.addItem(.separator())
        let refreshItem = item(store.currentPageIsRefreshing ? "正在刷新…" : "刷新当前页", action: #selector(refresh))
        refreshItem.isEnabled = !store.currentPageIsRefreshing
        menu.addItem(refreshItem)

        menu.addItem(.separator())
        let nightWatchItem = item(
            store.isNightWatchActive ? "关闭 AI 24小时待命（恢复系统休眠）" : "开启 AI 24小时待命",
            action: #selector(toggleNightWatch))
        nightWatchItem.state = store.isNightWatchActive ? .on : .off
        nightWatchItem.toolTip = "熄屏待命让显示器真正休眠、电脑继续运行；唤醒后可能需要解锁。可视待命保持屏幕亮着。"
        menu.addItem(nightWatchItem)
        let modeItem = NSMenuItem(title: "待命方式：\(store.nightWatchMode.title)", action: nil, keyEquivalent: "")
        modeItem.submenu = makeNightWatchModeMenu()
        menu.addItem(modeItem)
        for report in store.nightWatchDisplayStatuses {
            let status = NSMenuItem(title: "\(report.name)：\(report.message)", action: nil, keyEquivalent: "")
            status.isEnabled = false
            menu.addItem(status)
        }
        if store.pendingBrightnessRecovery {
            let recover = item("恢复旧版屏幕亮度并退出待命", action: #selector(recoverDisplayBrightness))
            recover.keyEquivalent = "r"
            recover.keyEquivalentModifierMask = [.command, .option, .control]
            menu.addItem(recover)
            if !store.recoveryShortcutAvailable {
                let warning = NSMenuItem(title: "全局恢复快捷键不可用，请使用此菜单", action: nil, keyEquivalent: "")
                warning.isEnabled = false
                menu.addItem(warning)
            }
        }

        menu.addItem(.separator())
        menu.addItem(item(focusActionTitle, action: #selector(toggleFocus)))
        if store.focusState.phase == .resting {
            menu.addItem(item("跳过本次休息", action: #selector(skipFocusBreak)))
            if store.focusState.postponesUsed < 1 {
                menu.addItem(item("推迟休息 5 分钟", action: #selector(postponeFocusBreak)))
            }
        }
        let workItem = NSMenuItem(title: "专注时长：\(store.focusSettings.workMinutes) 分钟", action: nil, keyEquivalent: "")
        let workMenu = NSMenu(title: "专注时长")
        for minutes in WorkSessionSettings.workChoices {
            let option = item("\(minutes) 分钟", action: #selector(changeFocusWorkMinutes(_:)))
            option.representedObject = minutes
            option.state = store.focusSettings.workMinutes == minutes ? .on : .off
            workMenu.addItem(option)
        }
        workItem.submenu = workMenu
        menu.addItem(workItem)
        let breakItem = NSMenuItem(title: "休息时长：\(store.focusSettings.breakMinutes) 分钟", action: nil, keyEquivalent: "")
        let breakMenu = NSMenu(title: "休息时长")
        for minutes in WorkSessionSettings.breakChoices {
            let option = item("\(minutes) 分钟", action: #selector(changeFocusBreakMinutes(_:)))
            option.representedObject = minutes
            option.state = store.focusSettings.breakMinutes == minutes ? .on : .off
            breakMenu.addItem(option)
        }
        breakItem.submenu = breakMenu
        menu.addItem(breakItem)
        let resetFocusItem = item("重置专注计时", action: #selector(resetFocus))
        resetFocusItem.isEnabled = store.focusState.isActive
        menu.addItem(resetFocusItem)
        let focusRowItem = item("在 Mini 条显示专注倒计时", action: #selector(toggleFocusRow))
        focusRowItem.state = store.showsFocusRow ? .on : .off
        focusRowItem.toolTip = "关闭后专注计时仍在后台运行，到点照样响铃；只是 Mini 条不再占一行。"
        menu.addItem(focusRowItem)

        menu.addItem(.separator())
        for size in CompactPanelSize.allCases {
            let sizeItem = item("大小：\(size.title)", action: #selector(changeSize(_:)))
            sizeItem.representedObject = size.rawValue
            sizeItem.state = size == CompactPanelSize.load() ? .on : .off
            menu.addItem(sizeItem)
        }
        for form in CompactPanelForm.allCases {
            let formItem = item("形态：\(form.title)", action: #selector(changePanelForm(_:)))
            formItem.representedObject = form.rawValue
            formItem.state = form == store.panelForm ? .on : .off
            menu.addItem(formItem)
        }
        menu.addItem(.separator())
        let autoHideItem = item("自动隐藏未打开应用的账户", action: #selector(toggleAutoHide))
        autoHideItem.state = store.autoHideInactiveAccounts ? .on : .off
        // 文案由策略生成（`AccountVisibility.autoHideMenuToolTip`）：以前手写只列了 5 个应用，
        // 策略已经覆盖 9 个，加来源就得记着改文案，必然过期。
        autoHideItem.toolTip = AccountVisibility.autoHideMenuToolTip
        menu.addItem(autoHideItem)
        let pricingRowItem = item("在 Mini 条显示省钱灯", action: #selector(togglePricingRow))
        pricingRowItem.state = store.showsPricingRow ? .on : .off
        pricingRowItem.toolTip = "显示 DeepSeek 当前谷时/峰时与距下次变价的秒级倒计时；点这一行查看完整折扣与免费时段。"
        menu.addItem(pricingRowItem)
        menu.addItem(item("打开余额配置文件", action: #selector(openBalanceConfig)))
        menu.addItem(item("隐藏浮窗（点击菜单栏图标找回）", action: #selector(hidePanel)))
        menu.addItem(item("恢复默认位置", action: #selector(resetPosition)))
        menu.addItem(item("关于 算力环", action: #selector(showAbout)))
        menu.addItem(.separator())
        menu.addItem(item("退出算力环", action: #selector(quit)))
        return menu
    }

    private func item(_ title: String, action: Selector) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
        return item
    }

    /// 菜单里的专注主入口：标题跟着当前阶段变化，点一下就是最可能的下一步。
    private var focusActionTitle: String {
        let remaining = store.focusRemainingText
        if store.focusState.isPaused { return "继续专注（剩余 \(remaining)）" }
        switch store.focusState.phase {
        case .idle: return "开始专注 \(store.focusSettings.workMinutes) 分钟"
        case .working: return "暂停专注（剩余 \(remaining)）"
        case .resting: return "结束休息，开始下一轮（剩余 \(remaining)）"
        }
    }

    private func makeNightWatchModeMenu() -> NSMenu {
        let modeMenu = NSMenu(title: "待命方式")
        for mode in NightWatchMode.allCases {
            let option = item(mode.title, action: #selector(changeNightWatchMode(_:)))
            option.representedObject = mode.rawValue
            option.state = store.nightWatchMode == mode ? .on : .off
            modeMenu.addItem(option)
        }
        return modeMenu
    }

    private func showMore() {
        guard let view = panel.contentView else { return }
        // 走 PanelMenuPresenter：默认实现就是原来那句 makeMenu().popUp(positioning:at:in:)，
        // 坐标与参数一字未改；自测换成记录器后能拿到「更多」这份菜单做同源性比对。
        PanelMenuPresenter.popUpAt(makeMenu(), CGPoint(x: view.bounds.maxX - 60, y: view.bounds.maxY - 42), view)
    }

    @objc private func openBalanceConfig() {
        guard let url = BalanceConfig.prepareTemplateFile() else { return }
        NSWorkspace.shared.open(url)
    }

    @objc private func hidePanel() { hidePanelAndStopSampling() }
    @objc private func toggleVisibility() {
        // 状态栏图标：右键与 Control+左键打开与「更多」同一份菜单；纯左键行为一字未改。
        if popStatusItemMenu(for: PanelEventProbe.current()) { return }
        if panel.isVisible {
            hidePanelAndStopSampling()
        } else {
            panel.orderFrontRegardless()
            if store.mode != .compact { panel.makeKey() }
            reportPanelVisibility()
            if store.mode == .balance { refreshBalancesIfStale() }
        }
    }

    /// 状态栏图标的「菜单分支」单独抽出来，入参就是事件本身：
    /// 生产路径由 `toggleVisibility` 传 `NSApp.currentEvent`，自测传进程内合成事件。
    /// 返回 true 表示这次点击归菜单、不再走左键显隐；事件不是右键 / Control+左键时返回 false，
    /// 纯左键的显隐逻辑因此和改动前完全一致。
    @discardableResult
    func popStatusItemMenu(for event: NSEvent?) -> Bool {
        guard let event,
              PanelMenuRouting.isStatusItemMenuTrigger(type: event.type, modifiers: event.modifierFlags) else {
            return false
        }
        if let button = statusItem?.button { PanelMenuPresenter.popUp(makeMenu(), event, button) }
        return true
    }

    @objc private func showRadar() { store.setMode(.radar) }
    @objc private func showLeaderboard() { store.setMode(.leaderboard) }
    @objc private func showNews() { store.setMode(.news) }
    @objc private func showBalance() { store.setMode(.balance) }
    /// 菜单入口要把面板带回屏上：尺寸已经对时 resize 会提前返回，
    /// 不显式 orderFront / makeKey 就会出现「当前页已是系统页、点了没反应」。
    @objc private func showSystem() {
        store.setMode(.system)
        panel.orderFrontRegardless()
        panel.makeKey()
        reportPanelVisibility()
    }
    @objc private func showQuota() { store.setMode(.quota) }
    @objc private func showProjects() { store.setMode(.projects) }
    @objc private func showPricing() { store.setMode(.pricing) }
    @objc private func refresh() { refreshData() }
    @objc private func quit() { NSApp.terminate(nil) }

    @objc private func showAbout() {
        if aboutWindow == nil {
            let content = UpgradeAboutView(store: store, retest: retestVideo)
            let window = NSWindow(contentViewController: NSHostingController(rootView: content))
            window.title = "关于算力环 · 升级自检"
            window.styleMask = [.titled, .closable, .resizable]
            window.isReleasedWhenClosed = false
            window.contentMinSize = NSSize(width: 430, height: 330)
            window.setContentSize(NSSize(width: 520, height: 470))
            window.center()
            aboutWindow = window
        }
        NSApp.activate(ignoringOtherApps: true)
        aboutWindow?.makeKeyAndOrderFront(nil)
    }

    @objc private func changeSize(_ sender: NSMenuItem) {
        guard let rawValue = sender.representedObject as? String,
              let size = CompactPanelSize(rawValue: rawValue)
        else { return }
        size.save()
        resize(for: store.mode)
    }

    @objc private func changePanelForm(_ sender: NSMenuItem) {
        guard let rawValue = sender.representedObject as? String,
              let form = CompactPanelForm(rawValue: rawValue)
        else { return }
        store.setPanelForm(form)
        applyPanelFormChange()
        refreshHostedContent?()
    }

    /// 形态切换后立即重算尺寸与位置：不做动画，避免持久化时拿到中间帧。
    private func applyPanelFormChange() {
        guard store.mode == .compact else { return }
        let previous = suppressAnimations
        suppressAnimations = true
        // 记住切换前的形态：只有「竖条 → 横条」时才需要把窗口拉回横条保存的位置，
        // 此时窗口还停在竖条坐标上，绝不能把它写进横条的位置键。
        let wasRail = displayedForm == .rail
        resize(for: .compact)
        if store.panelForm == .bar, wasRail, let barOrigin = storedBarOrigin() {
            // 回到横条原来保存的位置，而不是竖条当前所在的坐标。
            compactOrigin = barOrigin
            let size = panelSize(for: .compact)
            let proposed = CGRect(origin: barOrigin, size: size)
            let visible = (panel.screen ?? NSScreen.main)?.visibleFrame ?? proposed
            panel.setFrame(PanelFrameLayout.clamped(proposed, to: visible), display: true)
        }
        suppressAnimations = previous
        panel.orderFrontRegardless()
    }

    @objc private func toggleAutoHide() {
        store.setAutoHideInactiveAccounts(!store.autoHideInactiveAccounts)
        refreshHostedContent?()
    }

    @objc private func togglePricingRow() {
        store.setShowsPricingRow(!store.showsPricingRow)
        refreshHostedContent?()
    }

    @objc private func changeNightWatchMode(_ sender: NSMenuItem) {
        guard let value = sender.representedObject as? String, let mode = NightWatchMode(rawValue: value) else { return }
        store.setNightWatchMode(mode)
    }

    @objc private func recoverDisplayBrightness() { store.recoverDisplayBrightness() }

    @objc private func toggleNightWatch() {
        store.toggleNightWatch()
        refreshHostedContent?()
    }

    @objc private func toggleFocus() {
        store.toggleFocus()
        refreshHostedContent?()
    }

    @objc private func skipFocusBreak() {
        store.skipFocusBreak()
        refreshHostedContent?()
    }

    @objc private func postponeFocusBreak() {
        store.postponeFocusBreak()
        refreshHostedContent?()
    }

    @objc private func resetFocus() {
        store.resetFocus()
        refreshHostedContent?()
    }

    @objc private func toggleFocusRow() {
        store.setShowsFocusRow(!store.showsFocusRow)
        refreshHostedContent?()
    }

    @objc private func changeFocusWorkMinutes(_ sender: NSMenuItem) {
        guard let minutes = sender.representedObject as? Int else { return }
        store.setFocusWorkMinutes(minutes)
        refreshHostedContent?()
    }

    @objc private func changeFocusBreakMinutes(_ sender: NSMenuItem) {
        guard let minutes = sender.representedObject as? Int else { return }
        store.setFocusBreakMinutes(minutes)
        refreshHostedContent?()
    }

    @objc private func resetPosition() {
        if store.panelForm == .rail {
            UserDefaults.standard.removeObject(forKey: RailKeys.edge)
            UserDefaults.standard.removeObject(forKey: RailKeys.topY)
            UserDefaults.standard.removeObject(forKey: RailKeys.x)
            guard let visible = (panel.screen ?? NSScreen.main)?.visibleFrame else { return }
            let railFrame = defaultRailFrame(size: railSize())
            persistRailPosition(railFrame)
            if store.mode == .compact {
                setFrameKeepingVisible(railFrame)
            } else {
                let size = panelSize(for: store.mode)
                setFrameKeepingVisible(CGRect(x: visible.maxX - size.width, y: visible.maxY - size.height - 20,
                                              width: size.width, height: size.height))
            }
            panel.orderFrontRegardless()
            return
        }
        UserDefaults.standard.removeObject(forKey: PositionKeys.x)
        UserDefaults.standard.removeObject(forKey: PositionKeys.y)
        let size = panelSize(for: store.mode)
        guard let visible = (panel.screen ?? NSScreen.main)?.visibleFrame else { return }
        let frame = CGRect(x: visible.maxX - size.width - 20, y: visible.maxY - size.height - 20,
                           width: size.width, height: size.height)
        setFrameKeepingVisible(frame)
        saveDraggedPosition()
        panel.orderFrontRegardless()
    }
}

// MARK: - 右键自测钩子

/// 只给 `RightClickSelfTest` 用的读回入口。写在这里（而不是把私有成员改成 internal）是因为
/// Swift 的 `private` 对同文件扩展可见，这样既能让自测拿到面板窗口、状态栏按钮和两条菜单
/// 构造路径，又不放宽任何生产可见性。这几个成员本身不做任何事，也不改变行为。
extension EnergyPanelController {
    var rcTestPanel: NSWindow? { panel }
    var rcTestStatusButton: NSStatusBarButton? { statusItem?.button }
    func rcTestShowMore() { showMore() }
    @discardableResult func rcTestPopStatusItemMenu(_ event: NSEvent) -> Bool { popStatusItemMenu(for: event) }
    func rcTestToggleVisibility() { toggleVisibility() }

    /// 自测专用「静默切页」：只改 store 状态、按同一套布局把窗口尺寸算好，
    /// 窗口始终留在屏幕外（alpha=0）。生产切页走的 `resize(for:)` 里有
    /// `orderFrontRegardless()` 与 `makeKey()`，自测若直接调它会把用户正在用的应用的焦点抢走，
    /// 所以这里绕开那两行。SwiftUI 的内容只依赖 `store.mode` / `store.panelForm`，
    /// 视图树与真实切页完全一致，事件派发也不依赖窗口是否可见（本机实测）。
    func rcTestSetPage(form: CompactPanelForm, mode: EnergyPanelMode, step: ((String) -> Void)? = nil) {
        rcTestQuietPageSwitch = true
        defer { rcTestQuietPageSwitch = false }
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            store.setPanelForm(form)
            step?("切页 setPanelForm 之后")
            store.setMode(mode)
            step?("切页 setMode 之后")
            panel.setFrame(CGRect(x: -30_000, y: -30_000, width: panelSize(for: mode).width,
                                  height: panelSize(for: mode).height), display: true)
            step?("切页 setFrame 之后")
            displayedMode = mode
            displayedForm = mode == .compact ? form : displayedForm
        }
    }

    /// 自测专用：把测试实例的状态栏图标从菜单栏收起来，避免用户菜单栏里凭空多出一个图标。
    /// 按钮对象本身仍在（`rcTestStatusButton` 还能拿到），只是不参与显示。
    func rcTestHideStatusItem() { statusItem?.isVisible = false }

    /// 自测专用：状态栏项自己的可见标记（按钮所在窗口由系统状态栏复用，读窗口的 isVisible 不算数）。
    var rcTestStatusItemIsVisible: Bool { statusItem?.isVisible ?? false }

    /// 自测专用：焦点取证。真正决定「用户焦点有没有被抢」的是 `NSApp.isActive` 与系统前后台应用，
    /// 不是本进程内部的 keyWindow —— 合成左键按下会让 AppKit 把面板记成本进程的 key 窗口，
    /// 但只要本进程没被激活、前台应用仍是用户那个，用户的输入焦点就没有变化。
    var rcTestFocusState: (keyWindow: String, isPanelKey: Bool, active: Bool, frontmost: String, frontmostIsUs: Bool) {
        let app = NSWorkspace.shared.frontmostApplication
        return (NSApp.keyWindow.map { String(describing: type(of: $0)) } ?? "nil",
                NSApp.keyWindow === panel, NSApp.isActive,
                "\(app?.bundleIdentifier ?? "?")/pid \(app?.processIdentifier ?? -1)",
                app?.processIdentifier == ProcessInfo.processInfo.processIdentifier)
    }
}
