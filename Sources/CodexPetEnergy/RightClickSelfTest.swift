import AppKit
import SwiftUI

/// 右键验证的「进程内合成事件」自测入口：`--right-click-self-test`。
///
/// 为什么这么验（约束：不许动用户鼠标、不许往用户会话注入真实点击）。本机实测见
/// `qa/right-click-2026-11-21/tools/synthetic-dispatch-probe.swift`，三条结论决定了这里的写法：
///   1. `window.sendEvent(NSEvent.mouseEvent(with: .rightMouseDown …))` 会正常走完
///      `hitTest` → `rightMouseDown`（Control+左键走 `mouseDown`），全程不碰系统光标、不进 HID 层。
///   2. AppKit 不会为这种合成事件设置 `NSApp.currentEvent`（真实队列事件才会），
///      所以 `hitTest` 需要 `PanelEventProbe` 兜底才看得到事件；生产路径恒为 nil，行为不变。
///   3. 窗口 `orderOut` 之后只剩 `hitTest`、处理器不再被调用；所以自测用
///      「alphaValue=0 + 屏幕外坐标」保证零视觉干扰，同时事件仍能送达。
///
/// 一条没能进程内验证的：往 NSControl（NSButton / 状态栏按钮）派发右键会进 AppKit 的单元跟踪、
/// 卡死主线程（实测超时）。因此状态栏那条只验自己的分支 `popStatusItemMenu(for:)`，
/// `sendAction(on:)` 掩码是否真把右键送进 action，必须由用户真鼠标在图标上右键一次确认。
///
/// 断言四件事 + 三条回归：
///   A 右键：每种形态/页面整片区域的每个采样点都要弹出菜单（记录器捕获）。
///   B Control+左键：同样要弹。
///   C 纯左键：不许误弹（左键行为没被改动带偏）。
///   D 同源性：右键 / Control+左键 / 状态栏右键拿到的 NSMenu 与点「更多」那份逐项一致。
///   F **不装探针、`NSApp.currentEvent` 全程为 nil** 时右键仍要弹出，且弹出那一刻的记录必须
///     证明「当时没有当前事件、也没装兜底事件」—— 这是 1.5.21 那个修复（判据从 hitTest 里的
///     当前事件，改成窗口 sendEvent 里的事件对象）唯一的正面证据。
///   G 反例：同一批点、同样的「没有当前事件」条件，用逐行复刻的修复前路由再跑一遍，
///     必须漏掉一部分点。没有 G，F 段可能只是在空转。
///
/// v1.5.21 修掉的盲区：1.5.20 之前 A 段是靠 `PanelEventProbe.install(...)` 兜底的，
/// `current()` 恒有值且恒是右键，于是「真实的 currentEvent 判定路径」从来没被验证过。
/// 现在 A/B/F 全部走窗口 `sendEvent` 的真实入口，探针只在 C2/负向对照里用到。
@MainActor
enum RightClickSelfTest {
    // MARK: 记录器

    final class Recorder {
        /// 一次「弹菜单」捕获。带上两个来源标记，用来证明这次弹出**不是**靠
        /// `NSApp.currentEvent` 或自测装入的合成事件蒙对的：
        ///   `currentEventWasNil` 弹出那一刻 `NSApp.currentEvent` 是否为 nil；
        ///   `probeWasEmpty` 弹出那一刻 `PanelEventProbe.synthetic` 是否为空（没装兜底事件）。
        struct Capture {
            let tag: String
            let view: NSView
            let menu: NSMenu
            let currentEventWasNil: Bool
            let probeWasEmpty: Bool
        }
        var captures: [Capture] = []
        var tag = ""
    }

    static let recorder = Recorder()

    private static func installRecorder() {
        PanelMenuPresenter.popUp = { [recorder] menu, _, view in
            recorder.captures.append(.init(tag: recorder.tag, view: view, menu: menu,
                                           currentEventWasNil: NSApp.currentEvent == nil,
                                           probeWasEmpty: PanelEventProbe.synthetic == nil))
        }
        PanelMenuPresenter.popUpAt = { [recorder] menu, _, view in
            recorder.captures.append(.init(tag: recorder.tag, view: view, menu: menu,
                                           currentEventWasNil: NSApp.currentEvent == nil,
                                           probeWasEmpty: PanelEventProbe.synthetic == nil))
        }
    }

    /// 数组越界安全取值：同源性差异打印用，避免 diff 时崩掉自测。
    private static func at(_ lines: [String], _ index: Int) -> String? {
        index < lines.count ? lines[index] : nil
    }

    private static func firstCapture(after tag: String) -> Recorder.Capture? {
        recorder.captures.first { $0.tag == tag }
    }

    // MARK: 菜单指纹

    /// 逐项比较用的指纹：标题 / 分隔线 / 可用状态 / 勾选状态 / 子菜单，全部递归展开。
    private static func signature(_ menu: NSMenu) -> [String] {
        var lines: [String] = []
        func walk(_ items: [NSMenuItem], _ depth: Int) {
            for item in items {
                let pad = String(repeating: "  ", count: depth)
                let kind = item.isSeparatorItem ? "────" : item.title
                lines.append("\(pad)\(kind)|enabled=\(item.isEnabled)|state=\(item.state.rawValue)|sub=\(item.submenu?.items.count ?? 0)")
                if let sub = item.submenu { walk(sub.items, depth + 1) }
            }
        }
        walk(menu.items, 0)
        return lines
    }

    // MARK: 事件

    static func makeEvent(_ type: NSEvent.EventType, _ mods: NSEvent.ModifierFlags,
                                  _ point: CGPoint, windowNumber: Int) -> NSEvent {
        NSEvent.mouseEvent(with: type, location: point, modifierFlags: mods,
                           timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: windowNumber,
                           context: nil, eventNumber: 0, clickCount: 1, pressure: 1.0)!
    }

    // 走过的弯路，记在这里免得下次再试：
    // 把投递改成「content.hitTest(point) 之后直接调用命中视图的 rightMouseDown」看着更温和（不碰窗口、
    // 也不会让 AppKit 记账），但它会让负向对照彻底失效 —— HEAD 的老路由在这条路径下 346/346 全弹，
    // 因为直接调用命中视图的处理器等于跳过了 AppKit「命中之后要不要把事件交出去、中途谁吞掉」这一段，
    // 而那一段正是这个 bug 的现场。测试必须能测出老代码是坏的，所以自测保留 window.sendEvent 派发。

    /// 装事件 → 派发给窗口 → 清事件。返回值是这次派发弹出的菜单份数。
    @discardableResult
    private static func dispatch(_ type: NSEvent.EventType, _ mods: NSEvent.ModifierFlags,
                                 _ point: CGPoint, in window: NSWindow, tag: String) -> Int {
        let event = makeEvent(type, mods, point, windowNumber: window.windowNumber)
        let before = recorder.captures.count
        recorder.tag = tag
        PanelEventProbe.install(event)
        window.sendEvent(event)
        PanelEventProbe.clear()
        recorder.tag = ""
        return recorder.captures.count - before
    }

    /// 闭合 AppKit 的「左键按下」记账：用 `sendEvent` 派发左键按下之后如果一直不抬起，
    /// 系统会把这个窗口当作按键仍未放开，后面的事件就不再送到视图（本机负向对照实测：
    /// 跑到第 4~5 组时 hitTest 仍正确，但任何处理器都收不到事件）。
    /// 抬起固定打在左上角 (2,2) 这种空白角点，避免在按钮上凑成一次完整点击。
    private static func releaseMouseDown(in window: NSWindow) {
        _ = dispatch(.leftMouseUp, [], CGPoint(x: 2, y: 2), in: window, tag: "release")
    }

    /// 完整一击：按下 + 抬起。只派发「按下」会在 AppKit 里留下按键仍未抬起的状态，
    /// 负向对照跑到第 4~5 组后窗口就不再把事件送到处理器（本机实测），所以右键一律按一整击派发。
    @discardableResult
    private static func dispatchClick(_ type: NSEvent.EventType, _ upType: NSEvent.EventType,
                                      _ mods: NSEvent.ModifierFlags, _ point: CGPoint,
                                      in window: NSWindow, tag: String) -> Int {
        let before = recorder.captures.count
        _ = dispatch(type, mods, point, in: window, tag: tag)
        let popped = recorder.captures.count - before
        _ = dispatch(upType, mods, point, in: window, tag: tag + "-up")
        return popped
    }

    /// 完整一击，但**不装任何探针**：全程 `NSApp.currentEvent == nil`、`PanelEventProbe.synthetic == nil`。
    ///
    /// 这是这一版修 bug 的核心证据通道 —— 修复前的路由必须在 `hitTest` 里读到「当前事件」才知道
    /// 该不该接管右键；修复后由窗口 `sendEvent(_:)` 拿事件对象直接判定，因此条件再苛刻也照样弹出。
    @discardableResult
    private static func dispatchBare(_ type: NSEvent.EventType, _ upType: NSEvent.EventType,
                                     _ mods: NSEvent.ModifierFlags, _ point: CGPoint,
                                     in window: NSWindow, tag: String) -> Int {
        PanelEventProbe.clear()
        let before = recorder.captures.count
        recorder.tag = tag
        window.sendEvent(makeEvent(type, mods, point, windowNumber: window.windowNumber))
        let popped = recorder.captures.count - before
        recorder.tag = tag + "-up"
        window.sendEvent(makeEvent(upType, mods, point, windowNumber: window.windowNumber))
        recorder.tag = ""
        return popped
    }

    /// 进程内合成的「左键按下」会让 AppKit 把本进程记成 active（本机实测：只有 B / C / D 段那种
    /// 合成左键会，右键派发不会），而系统前台应用从头到尾没变过 —— 用户焦点其实没被动到。
    /// 但这会把「下一组配置开头」的焦点检查污染成假失败（v1.5.20 那轮 11 组就是这么来的），
    /// 所以每段派发完立刻还原，并把「哪一段翻转过」记下来供报告引用。
    private static func restoreInactive(_ stage: String, into flipped: inout [String]) {
        guard NSApp.isActive else { return }
        NSApp.deactivate()
        flipped.append(stage)
        if focusTrace {
            print("     [焦点] \(stage) 之后进程内被记为 active，已 deactivate 还原（前台应用未变）")
        }
    }

    /// 菜单栏取证：本进程在 status-bar 层（layer 25）上有几个在屏窗口。
    /// 0 = 测试实例没有往用户菜单栏里塞第二个图标；-1 = 系统窗口列表读不到，只能标未验证。
    private static func statusBarWindowCount() -> Int {
        let pid = Int(ProcessInfo.processInfo.processIdentifier)
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] else { return -1 }
        return list.filter { info in
            (info[kCGWindowOwnerPID as String] as? Int) == pid && (info[kCGWindowLayer as String] as? Int) == 25
        }.count
    }

    // MARK: 采样点

    /// 整片区域网格采样：步长随尺寸自适应，另加四角与中心，覆盖按钮、滚动区、拖拽条。
    /// 每边采样格数；`--grid N` 可调（验收方要求加密网格时用 40）。
    private static var moreGridSteps = 18

    /// `--negative-control`：额外用「修复前那份路由」在同一批点上跑一遍，证明自测真能判出问题。
    private static var negativeControl = false

    /// `--only 关键字`：只跑标签包含关键字的配置，用来判断问题是出在某个页面还是出在跑批顺序。
    private static var onlyFilter = ""

    /// `--probe-routing`：没弹出时补一条「hitTest 到底落到谁」的取证。
    private static var probeRouting = false

    /// `--focus-trace`：逐段打印 App 激活 / key 窗口 / 前台应用，用来定位「哪一步会让本进程变成活动应用」。
    private static var focusTrace = false

    /// 默认 true：自测进程用 `.prohibited` 启动策略 —— AppKit 从此不允许本进程成为活动应用，
    /// 窗口派发、key 窗口记账都不可能把用户的输入焦点抢走。`--allow-activate` 用来做对照。
    private static var disableActivation = true

    private static func trace(_ stage: String, panel: NSWindow? = nil) {
        // 焦点取证不受 --focus-trace 限制的部分由调用方决定；这里只在开了开关时打印。
        guard focusTrace else { return }
        let app = NSWorkspace.shared.frontmostApplication
        let keyName: String
        if let keyWindow = NSApp.keyWindow { keyName = String(describing: type(of: keyWindow)) } else { keyName = "nil" }
        let isPanelKey = panel != nil && NSApp.keyWindow === panel
        let active = NSApp.isActive
        let front = app?.bundleIdentifier ?? "?"
        print("     [焦点] \(stage)：active=\(active) keyWindow=\(keyName) 面板为 key=\(isPanelKey) 前台=\(front)")
    }

    private static func gridPoints(_ bounds: CGRect) -> [CGPoint] {
        var points: [CGPoint] = []
        let stepX = max(3, (bounds.width - 4) / CGFloat(moreGridSteps))
        let stepY = max(3, (bounds.height - 4) / CGFloat(moreGridSteps))
        var y = bounds.minY + 2
        while y <= bounds.maxY - 2 {
            var x = bounds.minX + 2
            while x <= bounds.maxX - 2 {
                points.append(CGPoint(x: x, y: y))
                x += stepX
            }
            y += stepY
        }
        for corner in [CGPoint(x: bounds.minX + 2, y: bounds.minY + 2),
                       CGPoint(x: bounds.maxX - 2, y: bounds.minY + 2),
                       CGPoint(x: bounds.minX + 2, y: bounds.maxY - 2),
                       CGPoint(x: bounds.maxX - 2, y: bounds.maxY - 2),
                       CGPoint(x: bounds.midX, y: bounds.midY)] where !points.contains(where: { $0 == corner }) {
            points.append(corner)
        }
        return points
    }

    /// 契约里点名的区域：Mini 横条顶行/中部/底行/右端，竖条拖拽条/账户行/底部，展开页内容区/滚动区。
    private static func namedPoints(_ bounds: CGRect, kind: PanelRegionKind) -> [(String, CGPoint)] {
        func pt(_ fx: CGFloat, _ fy: CGFloat) -> CGPoint {
            CGPoint(x: bounds.minX + bounds.width * fx, y: bounds.minY + bounds.height * fy)
        }
        switch kind {
        case .rail:
            return [("竖条顶拖拽条", pt(0.5, 0.96)), ("竖条账户行", pt(0.5, 0.55)), ("竖条底部", pt(0.5, 0.04))]
        case .bar:
            return [("横条顶部行", pt(0.5, 0.85)), ("横条中部", pt(0.5, 0.5)),
                    ("横条底部行", pt(0.5, 0.15)), ("横条右端", pt(0.96, 0.5))]
        case .expanded:
            return [("展开页内容区", pt(0.5, 0.45)), ("展开页滚动区", pt(0.30, 0.18))]
        }
    }

    enum PanelRegionKind { case bar, rail, expanded }

    private struct Config {
        let tag: String
        let form: String
        let show: String
        let kind: PanelRegionKind
    }

    private static let configs: [Config] = [
        .init(tag: "Mini 横条 bar", form: "bar", show: "compact", kind: .bar),
        .init(tag: "贴边竖条 rail（整条任意位置）", form: "rail", show: "compact", kind: .rail),
        .init(tag: "展开页·总览", form: "bar", show: "balance", kind: .expanded),
        .init(tag: "展开页·账户", form: "bar", show: "quota", kind: .expanded),
        .init(tag: "展开页·今日用量", form: "bar", show: "projects", kind: .expanded),
        .init(tag: "展开页·使用趋势", form: "bar", show: "trends", kind: .expanded),
        .init(tag: "展开页·系统", form: "bar", show: "system", kind: .expanded),
        .init(tag: "展开页·省钱灯", form: "bar", show: "pricing", kind: .expanded),
        .init(tag: "展开页·情报(雷达)", form: "bar", show: "radar", kind: .expanded),
        .init(tag: "展开页·情报(模型榜)", form: "bar", show: "leaderboard", kind: .expanded),
        .init(tag: "展开页·情报(资讯)", form: "bar", show: "news", kind: .expanded),
    ]

    // MARK: 主流程

    static func run(arguments: [String] = []) -> Bool {
        setbuf(stdout, nil)
        if let index = arguments.firstIndex(of: "--grid"), index + 1 < arguments.count,
           let steps = Int(arguments[index + 1]), steps > 1 {
            moreGridSteps = min(steps, 120)
        }
        var dumpMenu = false
        if arguments.contains("--dump-menu") { dumpMenu = true }
        negativeControl = arguments.contains("--negative-control")
        if let onlyIndex = arguments.firstIndex(of: "--only"), onlyIndex + 1 < arguments.count {
            onlyFilter = arguments[onlyIndex + 1]
        }
        probeRouting = arguments.contains("--probe-routing")
        focusTrace = arguments.contains("--focus-trace")
        disableActivation = !arguments.contains("--allow-activate")
        _ = NSApplication.shared
        NSApp.setActivationPolicy(disableActivation ? .prohibited : .accessory)
        trace("NSApplication 建好、策略已设（\(disableActivation ? ".prohibited" : ".accessory")）")
        installRecorder()

        // 独立 UserDefaults 域 + startsTimers:false：不读写用户偏好、不起定时器、不发网络请求。
        let suite = "com.local.codex-pet-energy.rc-selftest"
        let fakeTimer = SystemSleepTimer(notifications: NotificationCenter(), addTimer: { _ in },
            beginActivity: { {} }, requestSleep: { "测试禁止系统休眠" }, sleptSeconds: { 0 })
        let store = EnergyStore(defaults: UserDefaults(suiteName: suite)!, now: .now,
                                startsTimers: false, nightWatch: NightWatchController(battery: { .unavailable }),
                                sleepTimer: fakeTimer)
        let controller = EnergyPanelController(store: store, refreshBalances: {}, refreshData: {})
        // 离屏透明测试窗默认模拟正常上屏，另测 WindowServer 丢窗。
        var onScreen = true
        controller.windowOnScreen = { _ in onScreen }
        trace("控制器建好之后")
        defer { UserDefaults.standard.removePersistentDomain(forName: suite) }

        guard let panel = controller.rcTestPanel, let content = panel.contentView else {
            print("❌ 自测面板没建起来"); return false
        }
        // 零视觉干扰：全透明 + 屏幕外。事件派发看的是视图树，不依赖窗口是否可见。
        panel.alphaValue = 0
        panel.setFrameOrigin(NSPoint(x: -30_000, y: -30_000))
        // 零打扰：测试实例不占菜单栏（按钮对象仍留着，E 段判定层要用）。
        controller.rcTestHideStatusItem()
        // 零打扰：如果创建面板的过程让本进程变成了活动应用，立刻把激活状态交还给系统。
        if NSApp.isActive {
            NSApp.deactivate()
            trace("尝试 deactivate 之后")
        }
        let startFocus = controller.rcTestFocusState
        let startFrontmost = startFocus.frontmost
        print("起始焦点：keyWindow=\(startFocus.keyWindow) 面板为 key=\(startFocus.isPanelKey)"
              + " App 活跃=\(startFocus.active) 前台应用=\(startFrontmost)")
        // 保险：本进程绝不该是前台。deactivate 对没激活的进程是空操作。
        if startFocus.active { NSApp.deactivate() }

        var failures: [String] = []
        ResetAlarmController.checkPanel(into: &failures)
        var totalPoints = 0, totalPops = 0
        var moreMenuDump: [String] = []
        var statusItemUnavailable = 0
        let loopStart = Date()
        print("== 算力环 右键进程内自测 ==")
        print("时间 \(Date()) / 不移动光标、不注入系统事件、不弹真实菜单、不读写用户偏好")
        print("面板 alphaValue=\(panel.alphaValue) origin=\(panel.frame.origin) isVisible=\(panel.isVisible)")

        for config in configs where onlyFilter.isEmpty || config.tag.contains(onlyFilter) {
            // 不用 control(form/show)：那条路径里有 orderFrontRegardless + makeKey，会抢用户焦点，
            // 也会把窗口拉回可见区。自测走静默切页，只改 store 与窗口尺寸。
            guard let form = CompactPanelForm(rawValue: config.form),
                  let mode = EnergyPanelMode(rawValue: config.show) else {
                failures.append("\(config.tag)：配置里的 form/show 不是合法枚举"); break
            }
            controller.rcTestSetPage(form: form, mode: mode, step: { label in
                if focusTrace { trace(label, panel: panel) }
            })
            panel.setFrameOrigin(NSPoint(x: -30_000, y: -30_000))
            if focusTrace { trace("setFrameOrigin 回屏幕外之后", panel: panel) }
            let focus = controller.rcTestFocusState
            // 只有「本进程被激活 / 成了前台」才算抢用户焦点；进程内 keyWindow 只是 AppKit 的记账。
            if focus.active || focus.frontmostIsUs {
                failures.append("\(config.tag)：测试实例激活或抢到前台（active=\(focus.active) frontmostIsUs=\(focus.frontmostIsUs)）")
            }
            let screenFrame = (panel.screen ?? NSScreen.main)?.frame ?? .zero
            let onScreen = screenFrame != .zero && panel.frame.intersects(screenFrame)
            if onScreen { failures.append("\(config.tag)：测试窗口跑到了屏幕可见区域里") }
            let bounds = content.bounds
            let points = gridPoints(bounds)
            let named = namedPoints(bounds, kind: config.kind)

            // 诊断：这一组开始前，容器还能不能被命中（super.hitTest 走不走得到）。
            PanelEventProbe.clear()
            let rawHits = points.reduce(0) { $0 + (content.hitTest($1) != nil ? 1 : 0) }
            if focusTrace { trace("切页 + hitTest 之后", panel: panel) }
            print("")
            let attached = content.window != nil
            let statusOK = controller.rcTestStatusButton != nil
            print("[诊断 \(config.tag)] isVisible=\(panel.isVisible) panelAlpha=\(panel.alphaValue)"
                  + " containerHidden=\(content.isHidden) containerAlpha=\(content.alphaValue)")
            print("                 bounds=\(Int(bounds.width))×\(Int(bounds.height)) windowAttached=\(attached)"
                  + " 无事件时能命中 \(rawHits)/\(points.count) 点 状态栏按钮有=\(statusOK)")
            print("                 零打扰：App 活跃=\(focus.active) 前台应用=\(focus.frontmost) 前台是本进程=\(focus.frontmostIsUs)"
                  + " keyWindow=\(focus.keyWindow) 面板为 key=\(focus.isPanelKey)"
                  + " 窗口在屏幕外=\(!onScreen)"
                  + " 状态栏项 isVisible=\(controller.rcTestStatusItemIsVisible)"
                  + " 本进程菜单栏在屏窗口=\(statusBarWindowCount()) 个")

            // 本组内「进程内 active 被合成事件翻成 true」的段名，供报告与诊断行引用。
            var activationStages: [String] = []

            // A. 右键网格扫描
            var missed: [CGPoint] = []
            var toContainer = 0
            for point in points {
                totalPoints += 1
                if dispatchClick(.rightMouseDown, .rightMouseUp, [], point, in: panel, tag: "right") > 0 {
                    totalPops += 1
                    if let last = recorder.captures.last, last.view === content { toContainer += 1 }
                } else {
                    missed.append(point)
                }
            }

            trace("A 右键网格之后", panel: panel)
            restoreInactive("A 右键网格", into: &activationStages)
            // B. Control+左键：点名区域全测 + 网格每 7 点抽 1
            let ctrlPoints = named.map(\.1) + stride(from: 0, to: points.count, by: 7).map { points[$0] }
            let ctrlMissed = ctrlPoints.filter {
                let popped = dispatch(.leftMouseDown, [.control], $0, in: panel, tag: "ctrl") > 0
                releaseMouseDown(in: panel)
                return !popped
            }

            trace("B Control+左键之后", panel: panel)
            restoreInactive("B Control+左键", into: &activationStages)
            // C. 纯左键不许误弹（只派发按下，避免进任何单元的跟踪循环）
            let leftPoints = named.map(\.1) + stride(from: 0, to: points.count, by: 11).map { points[$0] }
            var leftPopped = 0
            for point in leftPoints {
                leftPopped += dispatch(.leftMouseDown, [], point, in: panel, tag: "left")
                releaseMouseDown(in: panel)
            }

            trace("C 纯左键之后", panel: panel)
            restoreInactive("C 纯左键", into: &activationStages)
            // C2. 左键的命中路由不能因为这次改动发生变化：
            //     对每个采样点比两次 hitTest —— 「没有事件」时（=修复前那种不劫持右键的写法）
            //     与「装成纯左键按下」时，只要两者落到不同的视图，就说明左键被改到了。
            //     允许的唯一差异是：容器自己接管拖拽的那条分支（原本就存在）。
            var leftRoutingChanged = 0
            for point in stride(from: 0, to: points.count, by: 5).map({ points[$0] }) {
                // 无边框窗口里 contentView 的 bounds 坐标就是其父视图（窗口）坐标，可直接喂 hitTest。
                PanelEventProbe.clear()
                let plain = content.hitTest(point)
                PanelEventProbe.install(makeEvent(.leftMouseDown, [], point, windowNumber: panel.windowNumber))
                let routed = content.hitTest(point)
                PanelEventProbe.clear()
                if plain !== routed { leftRoutingChanged += 1 }
            }

            trace("C2 hitTest 对比之后", panel: panel)
            // D. 同源性：三条右键路径 vs 「更多」（记录器直接收到 makeMenu() 交出来的那份）
            recorder.captures.removeAll()
            let midPoint = points[points.count / 2]
            _ = dispatch(.leftMouseDown, [.control], midPoint, in: panel, tag: "ctrl")
            releaseMouseDown(in: panel)
            _ = dispatchClick(.rightMouseDown, .rightMouseUp, [], midPoint, in: panel, tag: "right")
            recorder.tag = "more"
            controller.rcTestShowMore()
            recorder.tag = "status"
            _ = controller.rcTestPopStatusItemMenu(makeEvent(.rightMouseDown, [], CGPoint(x: 8, y: 8), windowNumber: 0))
            recorder.tag = ""
            let rightMenu = firstCapture(after: "right").map { signature($0.menu) } ?? []
            let ctrlMenu = firstCapture(after: "ctrl").map { signature($0.menu) } ?? []
            let moreMenu = firstCapture(after: "more").map { signature($0.menu) } ?? []
            trace("D 同源性（ctrl/right/更多/状态栏）之后", panel: panel)
            let baseline: BaselineSweepResult? = negativeControl
                ? baselineSweep(store: store, size: bounds.size, points: points, named: named) : nil
            let statusMenu = firstCapture(after: "status").map { signature($0.menu) } ?? []
            restoreInactive("D 同源性", into: &activationStages)
            trace("E 负向对照之后", panel: panel)
            if let dump = firstCapture(after: "more") { moreMenuDump = signature(dump.menu) }

            // F. 修复后的路径不依赖「当前事件」：不装探针（`NSApp.currentEvent` 全程 nil），
            //    直接把事件交给窗口 —— 整片网格 + 点名区域每个点都必须弹出，且弹出那一刻确实是「无当前事件」。
            //    用整片网格而不是抽样：G 段的反例要拿同一批点做对照，抽样会让「漏了多少点」失真
            //    （背景缝隙本来就能靠响应链弹出来，只有被 SwiftUI 子视图盖住的点才复现用户看到的 bug）。
            let barePoints = named.map(\.1) + points
            var bareMissed: [CGPoint] = []
            for point in barePoints {
                if dispatchBare(.rightMouseDown, .rightMouseUp, [], point, in: panel, tag: "bare") == 0 {
                    bareMissed.append(point)
                }
            }
            let bareCaptures = recorder.captures.filter { $0.tag == "bare" }
            // 弹出那一刻必须真的是「没有当前事件、也没装兜底事件」，否则这条测试就是空转。
            let bareLeaked = bareCaptures.filter { !$0.currentEventWasNil || !$0.probeWasEmpty }
            restoreInactive("F 无当前事件右键", into: &activationStages)

            // G. 反例：把修复前那份路由逐行复刻出来，在**同样没有当前事件**的条件下跑同一批点。
            //    旧实现只能在 hitTest 里读「当前事件」才知道该不该接管右键，读不到就只能把事件
            //    交还给 SwiftUI；被按钮 / ScrollView / TimelineView 吃掉的点永远弹不出来。
            //    这条对照用来证明 F 段不是空转：同一条件、同一批点，旧代码必然漏。
            let oldBare = baselineWithoutCurrentEvent(store: store, size: bounds.size, points: barePoints)
            restoreInactive("G 旧路由反例", into: &activationStages)

            let elapsed = Date().timeIntervalSince(loopStart)
            print("")
            print("【\(config.tag)】(累计 \(String(format: "%.1f", elapsed))s) 窗口 \(Int(bounds.width))×\(Int(bounds.height))，网格 \(points.count) 点，点名 \(named.count) 处")
            print("  A 右键：弹出 \(points.count - missed.count)/\(points.count)，事件落到容器本体 \(toContainer)")
            if !missed.isEmpty && probeRouting {
                for point in missed.prefix(3) {
                    let event = makeEvent(.rightMouseDown, [], point, windowNumber: panel.windowNumber)
                    PanelEventProbe.install(event)
                    let target = content.hitTest(point)
                    PanelEventProbe.clear()
                    print("     取证：点 (\(Int(point.x)),\(Int(point.y))) 的 hitTest 落到 "
                          + "\(target === content ? "容器本体（本该弹）" : String(describing: type(of: target ?? NSView())))"
                          + "，事件 windowNumber=\(panel.windowNumber) 派发后没弹出 → 事件根本没送到处理器")
                }
            }
            if !missed.isEmpty {
                let head = missed.prefix(8).map { "(\(Int($0.x)),\(Int($0.y)))" }.joined(separator: " ")
                print("     ❌ 未弹出：\(head)" + (missed.count > 8 ? " …共 \(missed.count) 个" : ""))
                failures.append("\(config.tag)：右键 \(missed.count) 个采样点没弹出菜单")
            }
            if ctrlMissed.isEmpty { print("  B Control+左键：\(ctrlPoints.count) 点全部弹出 ✅") }
            else { print("  B ❌ Control+左键 \(ctrlMissed.count) 点没弹出"); failures.append("\(config.tag)：Control+左键 \(ctrlMissed.count) 点没弹出") }
            if leftPopped == 0 { print("  C 纯左键：\(leftPoints.count) 点都没误弹菜单 ✅") }
            else { print("  C ❌ 纯左键误弹 \(leftPopped) 次"); failures.append("\(config.tag)：纯左键误弹菜单 \(leftPopped) 次") }
            print("  C2 左键命中路由：\(leftRoutingChanged) 个点与「无事件」时不同（拖拽分支本身会不同，只作参考）")
            let sameSource = rightMenu == ctrlMenu && rightMenu == moreMenu
                && (statusMenu.isEmpty || rightMenu == statusMenu)
            if moreMenu.isEmpty || rightMenu.isEmpty {
                failures.append("\(config.tag)：没抓到菜单指纹，同源性无法判定")
                print("  D ❌ 抓不到菜单指纹")
            } else if sameSource && statusMenu.isEmpty {
                print("  D 同源性：右键 = Control+左键 = 「更多」逐项一致（\(moreMenu.count) 行，含子菜单）✅；"
                      + "状态栏那条本轮取不到按钮，只在 E 段单独判定")
                statusItemUnavailable += 1
            } else if sameSource {
                print("  D 同源性：右键 = Control+左键 = 「更多」 = 状态栏右键，逐项一致（\(moreMenu.count) 行，含子菜单）✅")
            } else {
                print("  D ❌ 同源性不一致：更多 \(moreMenu.count) 行 / 右键 \(rightMenu.count) 行 / Control \(ctrlMenu.count) 行 / 状态栏 \(statusMenu.count) 行")
                failures.append("\(config.tag)：右键 / Control+左键 / 「更多」 / 状态栏的菜单指纹不一致")
            }
            if !sameSource {
                for i in 0..<max(moreMenu.count, rightMenu.count) where at(moreMenu, i) != at(rightMenu, i) {
                    print("     差异第 \(i) 行：更多[\(at(moreMenu, i) ?? "<无>")] vs 右键[\(at(rightMenu, i) ?? "<无>")]")
                }
                for i in 0..<max(moreMenu.count, ctrlMenu.count) where at(moreMenu, i) != at(ctrlMenu, i) {
                    print("     差异第 \(i) 行：更多[\(at(moreMenu, i) ?? "<无>")] vs Control[\(at(ctrlMenu, i) ?? "<无>")]")
                }
            }
            if let baseline {
                print("  E 负向对照（逐行复刻修复前那份路由，同一批采样点）：")
                print("     右键 \(baseline.rightPops)/\(baseline.rightTotal) 点弹出；"
                      + "Control+左键 \(baseline.ctrlPops)/\(baseline.ctrlTotal) 点弹出；"
                      + "菜单对象是否为容器本体：\(baseline.toContainer ? "是" : "否")")
                if baseline.rightPops == baseline.rightTotal {
                    failures.append("\(config.tag)：负向对照里基线路由也全弹，说明这一组对照无效，需人工复核")
                } else {
                    print("     → 修复前这条路径确实弹不出来（\(baseline.rightTotal - baseline.rightPops)/\(baseline.rightTotal) 点被 SwiftUI 吞掉），"
                          + "自测不是空跑 ✅")
                }
            }

            // F / G：这一版的核心断言 —— 修复后不依赖「当前事件」，修复前依赖且必然漏。
            print("  F 无当前事件（不装探针，NSApp.currentEvent=nil）右键："
                  + "\(barePoints.count - bareMissed.count)/\(barePoints.count) 点弹出"
                  + (bareMissed.isEmpty ? " ✅" : " ❌ 未弹出 \(bareMissed.count) 点"))
            print("     弹出时刻的取证：捕获 \(bareCaptures.count) 次，其中 currentEvent=nil 且无兜底事件的 "
                  + "\(bareCaptures.count - bareLeaked.count) 次"
                  + (bareLeaked.isEmpty ? " ✅（判据只可能来自事件对象本身）" : " ❌ 有 \(bareLeaked.count) 次是靠 currentEvent / 探针蒙对的"))
            if !bareMissed.isEmpty {
                failures.append("\(config.tag)：无当前事件时右键 \(bareMissed.count) 个采样点没弹出菜单")
            }
            if !bareLeaked.isEmpty {
                failures.append("\(config.tag)：\(bareLeaked.count) 次弹出发生在有 currentEvent 或装了探针的条件下，不能证明路径不依赖它")
            }
            let oldBarePops = oldBare.filter { $0 }.count
            // 「旧实现漏、新实现弹」的点数：这才是被这次修复救回来的现场。
            let rescuedByFix = (0..<min(oldBare.count, barePoints.count)).filter { index in
                !oldBare[index] && !bareMissed.contains(barePoints[index])
            }.count
            print("  G 反例（同一批 \(oldBare.count) 点、同样没有当前事件，用修复前的逐行复刻跑）："
                  + "旧实现弹出 \(oldBarePops)/\(oldBare.count) 点")
            if oldBare.isEmpty {
                failures.append("\(config.tag)：反例对照没跑起来（拿不到结果）")
            } else if oldBarePops == oldBare.count {
                failures.append("\(config.tag)：反例里旧实现也全弹，说明这一组对照无效，需人工复核")
            } else if rescuedByFix == 0 {
                failures.append("\(config.tag)：反例虽漏但修好的点数也是 0，新测试可能空转")
            } else {
                print("     → 旧实现漏掉 \(oldBare.count - oldBarePops) 点，其中 \(rescuedByFix) 点被这次修复救回"
                      + "（这正是用户看到的「同一位置有时弹有时不弹」）✅")
            }
            print("  焦点：派发期间进程内 active 被置 true 的段="
                  + (activationStages.isEmpty ? "无" : activationStages.joined(separator: " / "))
                  + "（已即时还原；前台应用全程未变，不构成抢焦点）")
        }

        let endFocus = controller.rcTestFocusState
        print("")
        print("焦点对照：起始前台=\(startFrontmost) → 结束时前台=\(endFocus.frontmost)"
              + "；结束时 App 活跃=\(endFocus.active) 前台是本进程=\(endFocus.frontmostIsUs)"
              + "（两者都应为 false，且前台应用没变成测试实例）")
        print("结束时本进程菜单栏在屏窗口=\(statusBarWindowCount()) 个（0 = 菜单栏没多出图标）")
        if endFocus.active || endFocus.frontmostIsUs || endFocus.frontmost != startFrontmost {
            failures.append("零打扰：自测结束时前台应用/App 活跃状态与起始不一致（\(startFrontmost) → \(endFocus.frontmost)）")
        }

        // E. 状态栏分支 + 纯左键显隐回归
        print("")
        print("【状态栏图标】")
        let button = controller.rcTestStatusButton
        func statusEvent(_ type: NSEvent.EventType, _ mods: NSEvent.ModifierFlags) -> NSEvent {
            makeEvent(type, mods, CGPoint(x: 8, y: 8), windowNumber: button?.window?.windowNumber ?? 0)
        }
        recorder.captures.removeAll()
        let rightFired = controller.rcTestPopStatusItemMenu(statusEvent(.rightMouseDown, []))
        let ctrlUpFired = controller.rcTestPopStatusItemMenu(statusEvent(.leftMouseUp, [.control]))
        let plainUpFired = controller.rcTestPopStatusItemMenu(statusEvent(.leftMouseUp, []))
        let plainDownFired = controller.rcTestPopStatusItemMenu(statusEvent(.leftMouseDown, []))
        let pops = recorder.captures.count
        print("  状态栏按钮对象：\(button == nil ? "取不到（本机 NSStatusBar 在本进程没给出按钮）" : "有")")
        print("  命中菜单分支：右键=\(rightFired) Control+左键抬起=\(ctrlUpFired) 纯左键抬起=\(plainUpFired) 纯左键按下=\(plainDownFired)")
        print("  实际弹出记录：\(pops) 次（期望 2 次；本轮 D 段有 \(statusItemUnavailable) 组取不到按钮）")
        if button == nil {
            // 本机 NSStatusBar 在这个进程里没给出按钮：判定层还能验，弹出这一步只能标未验证。
            if !rightFired || !ctrlUpFired || plainUpFired || plainDownFired {
                failures.append("状态栏：菜单分支判定不符合预期（right=\(rightFired) ctrlUp=\(ctrlUpFired) plainUp=\(plainUpFired)）")
            } else {
                print("  判定层：右键 / Control+左键抬起 → 归菜单；纯左键 → 不归菜单 ✅")
                print("  ⚠ 弹出这一步本机取不到状态栏按钮对象，无法记录 → 标记为「未验证」，不做结论。")
            }
        } else if !rightFired || !ctrlUpFired || plainUpFired || plainDownFired || pops != 2 {
            failures.append("状态栏：菜单分支判定不符合预期（right=\(rightFired) ctrlUp=\(ctrlUpFired) plainUp=\(plainUpFired) pops=\(pops)）")
        }
        // 纯左键显隐回归先在 compact 条上跑：非 compact 时 `toggleVisibility` 的显示分支里有
        // `panel.makeKey()` —— 真机上那正是「点开面板要把输入焦点带过去」的既定行为，不是 bug，
        // 但自测不许打扰用户，所以切回 compact 再验证「纯左键 = 显 / 隐」这条本身。
        controller.rcTestSetPage(form: .rail, mode: .compact)
        panel.setFrameOrigin(NSPoint(x: -30_000, y: -30_000))
        for type in [NSEvent.EventType.rightMouseDown, .rightMouseUp, .leftMouseDown] {
            PanelEventProbe.install(statusEvent(type, []))
            controller.rcTestToggleVisibility()
            PanelEventProbe.clear()
            if !panel.isVisible {
                failures.append("状态栏：\(type) 意外隐藏了浮窗")
                panel.orderFrontRegardless()
            }
        }
        recorder.captures.removeAll()
        controller.rcTestShowMore()
        if let menu = recorder.captures.last?.menu {
            for title in ["检查更新与版本记录…", "意见反馈…"] {
                guard let option = menu.item(withTitle: title), option.target === controller,
                      let action = option.action, controller.responds(to: action) else {
                    failures.append("菜单入口缺失或不可执行：\(title)")
                    continue
                }
            }
            if menu.items.contains(where: { $0.title.hasPrefix("隐藏浮窗") || $0.title == "退出算力环" }) {
                failures.append("右键第一层可直接误选隐藏或退出")
            }
        } else { failures.append("未取得浮窗菜单") }
        if let menu = recorder.captures.last?.menu {
            func sleepOptions(_ menu: NSMenu?) -> NSMenu? {
                menu?.items.first { $0.title.hasPrefix("定时休眠") }?.submenu
            }
            if let options = sleepOptions(menu), let two = options.items.firstIndex(where: { $0.title == "2 小时后休眠" }) {
                options.performActionForItem(at: two)
                if abs((store.sleepDeadline?.timeIntervalSinceNow ?? 0) - 7200) > 2 {
                    failures.append("菜单设置两小时休眠未生效")
                }
                store.activate(.nightWatchMode)
                if let modes = sleepOptions(recorder.captures.last?.menu), modes.items.first?.title == "取消定时休眠" {
                    modes.performActionForItem(at: 0)
                }
                if store.sleepDeadline != nil { failures.append("待命菜单取消休眠未生效") }
            } else { failures.append("缺少两小时定时休眠入口") }
            controller.menuWillOpen(menu)
            onScreen = false
            controller.menuDidClose(menu)
            controller.rcTestShowMore()
            if recorder.captures.last?.menu.items.first?.title != "显示浮窗" {
                failures.append("WindowServer 未上屏时菜单缺少显示浮窗")
            }
            PanelEventProbe.install(statusEvent(.leftMouseUp, []))
            controller.rcTestToggleVisibility()
            PanelEventProbe.clear()
            if !panel.isVisible { failures.append("未上屏时点图标反而隐藏") }
            onScreen = true
            controller.menuWillOpen(menu)
            panel.orderOut(nil)
            controller.menuDidClose(menu)
            if !panel.isVisible { failures.append("菜单意外带走浮窗，关闭时未立即恢复") }
            controller.menuWillOpen(menu)
            controller.menuDidClose(menu)
            _ = controller.control(EnergyCLIRequest(command: "hide", value: nil))
            RunLoop.main.run(until: Date().addingTimeInterval(0.45))
            if panel.isVisible { failures.append("菜单关闭后撤销了用户主动隐藏") }
            controller.revealPanel()
        }
        let visibleBefore = panel.isVisible
        recorder.captures.removeAll()
        PanelEventProbe.install(statusEvent(.leftMouseUp, [])); controller.rcTestToggleVisibility(); PanelEventProbe.clear()
        let visibleMiddle = panel.isVisible
        controller.rcTestShowMore()
        if recorder.captures.last?.menu.items.first?.title != "显示浮窗" {
            failures.append("隐藏后菜单缺少首项显示浮窗")
        }
        recorder.captures.removeAll()
        PanelEventProbe.install(statusEvent(.leftMouseUp, [])); controller.rcTestToggleVisibility(); PanelEventProbe.clear()
        print("  纯左键显隐回归：\(visibleBefore) → \(visibleMiddle) → \(panel.isVisible)（应回到原值），期间误弹菜单 \(recorder.captures.count) 次")
        if visibleMiddle == visibleBefore || visibleBefore != panel.isVisible || !recorder.captures.isEmpty {
            failures.append("状态栏：纯左键显隐行为被改动带偏，或误弹了菜单")
        }
        if !panel.isVisible { panel.orderFrontRegardless(); panel.alphaValue = 0 }
        panel.orderOut(nil)
        controller.revealPanel()
        if !panel.isVisible || !NSScreen.screens.contains(where: { $0.visibleFrame.intersects(panel.frame) }) {
            failures.append("找回后浮窗未在屏幕上显示")
        }
        panel.setFrameOrigin(NSPoint(x: -30_000, y: -30_000))
        print("  ⚠ 未进程内验证：NSStatusBarButton 的 sendAction(on:) 掩码是否真把右键送进 action；")
        print("     原因是往 NSControl 派发右键会进 AppKit 单元跟踪并卡死主线程（本机实测超时）。")
        print("     这一条需要用户真鼠标在菜单栏图标上右键一次确认。")

        if dumpMenu {
            print("")
            print("== 菜单逐项清单（同源性比对用的原始数据，来自 makeMenu()）==")
            for (index, line) in moreMenuDump.enumerated() { print(String(format: "  %02d %@", index, line)) }
        }

        print("")
        print("===== 汇总 =====")
        print("网格采样合计 \(totalPoints) 点，右键弹出 \(totalPops) 次，耗时 \(String(format: "%.1f", Date().timeIntervalSince(loopStart)))s")
        if failures.isEmpty { print("结论：✅ 全部通过"); return true }
        for failure in failures { print("❌ \(failure)") }
        print("结论：❌ \(failures.count) 组不符合预期")
        return false
    }
}

// MARK: - 负向对照：逐行复刻「修复前」的那份 AppKit 路由

/// 抄自 `git show HEAD:Sources/CodexPetEnergy/PanelContentView.swift`（构建 107 的基线）的
/// `hitTest` / `mouseDown` / `isHeaderDragPoint`，只做了两处必要调整，不改判定规则本身：
///   1. 事件来源换成 `PanelEventProbe.current()`：基线读的是 `NSApp.currentEvent`，
///      而进程内合成事件不会设置它（本机实测），照抄会让左键分支根本进不去，对照反而失真；
///      换成同一个探针后，基线仍然只用当年那份「只收左键三类事件」的类型表。
///   2. 拖动/点击的副作用回调换成空实现：对照只看「菜单到底弹没弹」，不需要真的移动窗口。
///   3. 最后那行 `NSMenu.popUpContextMenu` 换成 `PanelMenuPresenter.popUp`——默认实现就是同一句
///      调用、同一组参数，只是自测里换了记录器；不改这一步的话，负向对照会真的弹出菜单并卡住主线程。
/// 基线没有 `isRail` 参数（那时横竖条都走 `isCompact()` 一条判断），这里保持原样。
final class BaselinePanelContentView<Content: View>: NSView {
    private let hostingView: NSHostingView<Content>
    private let menuProvider: () -> NSMenu
    private let isCompact: () -> Bool
    private var pointerTracking: CompactPointerTracking?
    private var dragWindowOrigin: CGPoint = .zero
    private var trackingCompact = false

    init(rootView: Content, menuProvider: @escaping () -> NSMenu, isCompact: @escaping () -> Bool) {
        hostingView = NSHostingView(rootView: rootView)
        self.menuProvider = menuProvider
        self.isCompact = isCompact
        super.init(frame: .zero)
        addSubview(hostingView)
    }

    @MainActor required init?(coder: NSCoder) { return nil }

    override func layout() {
        super.layout()
        hostingView.frame = bounds
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func hitTest(_ point: NSPoint) -> NSView? {
        guard let hit = super.hitTest(point) else { return nil }
        // Leave hover, help, right-click and accessibility routing in SwiftUI.
        if let type = PanelEventProbe.current()?.type,
           [.leftMouseDown, .leftMouseDragged, .leftMouseUp].contains(type),
           isCompact() || pointerTracking != nil || isHeaderDragPoint(convert(point, from: superview)) {
            return self
        }
        return hit
    }

    override func mouseDown(with event: NSEvent) {
        if let window, isCompact() || isHeaderDragPoint(convert(event.locationInWindow, from: nil)) {
            if event.modifierFlags.contains(.control) {
                rightMouseDown(with: event)
                return
            }
            trackingCompact = isCompact()
            pointerTracking = CompactPointerTracking(
                start: window.convertPoint(toScreen: event.locationInWindow),
                target: nil)
            dragWindowOrigin = window.frame.origin
            return
        }
        super.mouseDown(with: event)
    }

    override func rightMouseDown(with event: NSEvent) {
        // 基线这一行原本就是 NSMenu.popUpContextMenu(menuProvider(), with: event, for: self)；
        // 这里换成 PanelMenuPresenter.popUp（它的默认实现正是同一句、同一组参数），
        // 否则负向对照会在桌面真的弹出菜单并把主线程卡死。判定规则一个字没改。
        PanelMenuPresenter.popUp(menuProvider(), event, self)
    }

    private func isHeaderDragPoint(_ point: CGPoint) -> Bool {
        func find(in view: NSView) -> Bool {
            guard !view.isHidden else { return false }
            if let region = view as? PanelDragRegionView {
                return region.bounds.contains(region.convert(point, from: self))
            }
            return view.subviews.contains { find(in: $0) }
        }
        return find(in: hostingView)
    }
}

struct BaselineSweepResult {
    let rightPops: Int
    let rightTotal: Int
    let ctrlPops: Int
    let ctrlTotal: Int
    let toContainer: Bool
}

extension RightClickSelfTest {
    /// 在同一块屏幕外区域建一份「修复前」的面板，用同一批采样点跑一遍右键 / Control+左键。
    static func baselineSweep(store: EnergyStore, size: CGSize, points: [CGPoint],
                              named: [(String, CGPoint)]) -> BaselineSweepResult {
        let marker = NSMenu(title: "基线标记菜单")
        marker.addItem(withTitle: "基线路径捕获", action: nil, keyEquivalent: "")
        let view = EnergyPanelView(store: store, refresh: {}, showMore: {}, railScreenHeight: { size.height })
        let container = BaselinePanelContentView(rootView: view, menuProvider: { marker },
                                                 isCompact: { store.mode == .compact })
        let window = NSWindow(contentRect: CGRect(x: -30_000, y: -30_000, width: size.width, height: size.height),
                              styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = container
        window.alphaValue = 0
        window.orderFrontRegardless()
        window.layoutIfNeeded()

        var rightPops = 0
        var toContainer = false
        for point in points {
            if dispatchClick(.rightMouseDown, .rightMouseUp, [], point, in: window, tag: "baseline") > 0 {
                rightPops += 1
                if recorder.captures.last?.view === container { toContainer = true }
            }
        }
        var ctrlPops = 0
        let ctrlPoints = named.map(\.1) + stride(from: 0, to: points.count, by: 7).map { points[$0] }
        for point in ctrlPoints {
            if dispatch(.leftMouseDown, [.control], point, in: window, tag: "baselineCtrl") > 0 { ctrlPops += 1 }
            releaseMouseDown(in: window)
        }
        releaseMouseDown(in: window)
        window.orderOut(nil)
        // 注意：这里不能 recorder.captures.removeAll()——同源性比对（D 段）的捕获还在里面，
        // 清掉会让「状态栏那份菜单」凭空消失（本机踩过一次，表现是状态栏 0 行）。
        return BaselineSweepResult(rightPops: rightPops, rightTotal: points.count,
                                   ctrlPops: ctrlPops, ctrlTotal: ctrlPoints.count,
                                   toContainer: toContainer)
    }

    /// 这一版要的反例：同一批采样点、同样「不装探针 / `NSApp.currentEvent` 为 nil」的条件，
    /// 让**修复前那份路由**再跑一遍右键，逐点记下弹没弹。
    ///
    /// 旧实现只有在 `hitTest` 里读到「当前是右键」时才把命中收回容器，读不到就只能把事件
    /// 交还给 SwiftUI 子视图：被按钮 / ScrollView / TimelineView 吃掉的点永远弹不出来。
    /// 这正好复刻用户报的「同一坐标、同一手势，按下去的时机不同结果就不同」。
    ///
    /// - Returns: 与 `points` 一一对应的弹出结果；true = 该点弹出了菜单。
    static func baselineWithoutCurrentEvent(store: EnergyStore, size: CGSize,
                                            points: [CGPoint]) -> [Bool] {
        guard !points.isEmpty else { return [] }
        let marker = NSMenu(title: "基线标记菜单（无当前事件）")
        marker.addItem(withTitle: "基线路径捕获", action: nil, keyEquivalent: "")
        let view = EnergyPanelView(store: store, refresh: {}, showMore: {}, railScreenHeight: { size.height })
        let container = BaselinePanelContentView(rootView: view, menuProvider: { marker },
                                                 isCompact: { store.mode == .compact })
        let window = NSWindow(contentRect: CGRect(x: -30_000, y: -30_000, width: size.width, height: size.height),
                              styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = container
        window.alphaValue = 0
        window.orderFrontRegardless()
        window.layoutIfNeeded()

        var results: [Bool] = []
        results.reserveCapacity(points.count)
        for point in points {
            results.append(dispatchBare(.rightMouseDown, .rightMouseUp, [], point, in: window, tag: "bareOld") > 0)
        }
        window.orderOut(nil)
        return results
    }
}
