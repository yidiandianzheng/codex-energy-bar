import AppKit
import SwiftUI

// MARK: - 右键菜单触发边界的独立验收（QA 补测，v1.5.21 / build 110）
//
// 为什么单独一个可执行：
//   1. `--self-test` 在当前环境里是绿的，不能因为补测引入需要建窗口的用例而变成偶发红。
//   2. 这里的用例要么需要真窗口（`handleMenuTrigger` 的 `window != nil` 守卫），
//      要么需要有意的「预期失败」探针（拖拽中被右键打断的状态清理）。
//   3. 全程 `.prohibited` 激活策略 + 窗口在屏幕外 + alpha=0 + 菜单弹出被记录器替换，
//      不移动用户光标、不弹真实菜单、不写用户偏好。
//
// 用法：
//   swiftc ... -o PanelMenuTriggerEdge   # 见 qa/right-click-2026-11-24/tools/run-panel-menu-trigger.sh
//   ./PanelMenuTriggerEdge                # 核心断言必须全绿；隐患探针红=风险已证实（退出码 2）
//   ./PanelMenuTriggerEdge --require-no-hazard
//                                         # 额外要求隐患探针也全绿（修好后作为回归锁，退出码 1）
//   ./PanelMenuTriggerEdge --verbose      # 打印每条断言

private struct FixtureRoot: View {
    var body: some View {
        VStack(spacing: 0) {
            // 复刻竖条/横条顶部那条真正参与拖动的区域（9 pt），命中标记是 PanelDragRegion。
            Color.clear
                .frame(height: 9)
                .background(PanelDragRegion())
            Color.gray
        }
    }
}

@main
struct PanelMenuTriggerEdgeTests {
    // MARK: 记账

    private static var failures: [String] = []
    private static var hazardFailures: [String] = []
    private static var passes = 0
    private static var verbose = false

    @MainActor private static func expect(_ condition: Bool, _ name: String) {
        if condition {
            passes += 1
            if verbose { print("  PASS  \(name)") }
        } else {
            failures.append(name)
            print("  FAIL  \(name)")
        }
    }

    /// 隐患探针：故意断言「应该成立但目前不成立」的不变量。
    /// 红 = 风险已证实；绿 = 该风险不存在（或已被修掉）。
    @MainActor private static func expectNoHazard(_ condition: Bool, _ name: String, evidence: @autoclosure () -> String) {
        if condition {
            passes += 1
            if verbose { print("  PASS(无隐患)  \(name)") }
        } else {
            hazardFailures.append(name)
            print("  🚨 隐患证实  \(name)")
            let text = evidence()
            if !text.isEmpty { print("     证据：\(text)") }
        }
    }

    @MainActor private static func section(_ title: String) { print("\n== \(title) ==") }

    // MARK: 菜单记录器

    private final class MenuRecorder {
        var menus: [NSMenu] = []
        var views: [NSView] = []
    }

    @MainActor private static func installRecorder(_ recorder: MenuRecorder) {
        PanelMenuPresenter.popUp = { menu, _, view in
            recorder.menus.append(menu)
            recorder.views.append(view)
        }
        PanelMenuPresenter.popUpAt = { menu, _, view in
            recorder.menus.append(menu)
            recorder.views.append(view)
        }
    }

    @MainActor private static func makeEvent(_ type: NSEvent.EventType,
                                  _ modifiers: NSEvent.ModifierFlags = [],
                                  at point: CGPoint,
                                  in window: NSWindow?) -> NSEvent {
        NSEvent.mouseEvent(
            with: type, location: point, modifierFlags: modifiers,
            timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: window?.windowNumber ?? 0,
            context: nil, eventNumber: 1, clickCount: 1, pressure: 1.0
        )!
    }

    // MARK: 面板夹具

    @MainActor private static func makeFixture(size: CGSize = CGSize(width: 168, height: 220))
        -> (panel: EnergyFloatingPanel, content: PanelContentView<FixtureRoot>, drags: () -> Int) {
        let panel = EnergyFloatingPanel(
            contentRect: CGRect(origin: .zero, size: size),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        var dragCount = 0
        let content = PanelContentView(
            rootView: FixtureRoot(),
            menuProvider: { NSMenu(title: "夹具菜单") },
            dragDidEnd: { dragCount += 1 },
            isCompact: { true },
            isRail: { true },           // 竖条：只有顶部 9 pt 拖拽条可拖 —— 风险最高的形态
            activateCompactTarget: { _ in }
        )
        panel.contentView = content
        // 与生产一致的接法（EnergyPanelController init 里就是这么接的）
        panel.interceptMenuTrigger = { [weak content] event in
            content?.handleMenuTrigger(event) ?? false
        }
        panel.alphaValue = 0
        panel.setFrameOrigin(NSPoint(x: -30_000, y: -30_000))
        panel.orderFrontRegardless()
        panel.layoutIfNeeded()
        content.layoutSubtreeIfNeeded()
        return (panel, content, { dragCount })
    }

    /// 竖条顶部拖拽条的中心点（PanelContentView 坐标 / 窗口坐标，二者一致）。
    @MainActor private static func dragPoint(in content: NSView) -> CGPoint {
        func find(_ view: NSView) -> PanelDragRegionView? {
            if let region = view as? PanelDragRegionView { return region }
            for child in view.subviews { if let hit = find(child) { return hit } }
            return nil
        }
        guard let region = find(content), region.bounds.height > 0 else {
            return CGPoint(x: content.bounds.midX, y: content.bounds.maxY - 4)
        }
        let center = CGPoint(x: region.bounds.midX, y: region.bounds.midY)
        return region.convert(center, to: content.superview)
    }

    // MARK: 入口

    @MainActor static func main() {
        setbuf(stdout, nil)
        let app = NSApplication.shared
        // 绝不让本进程成为活动应用：窗口派发、key 窗口记账都不会碰用户的输入焦点。
        app.setActivationPolicy(.prohibited)

        verbose = CommandLine.arguments.contains("--verbose")
        let requireNoHazard = CommandLine.arguments.contains("--require-no-hazard")

        let recorder = MenuRecorder()
        installRecorder(recorder)

        print("== 浮窗右键 / Control+左键 边界补测 ==")
        print("时间 \(Date()) / 屏幕外窗口 + alpha=0 + 菜单弹出被记录器接管（不弹真实菜单、不写用户偏好）")

        routingRegressionLock()
        geometryCoversWholeWindow()
        handleMenuTriggerBoundaries(recorder)
        rapidRepeatedTrigger(recorder)
        controlLeftBypassesMouseDown(recorder)
        dragInterruptedByRightClick(recorder)
        closureDoesNotRetainContentView()
        resizeAnimationBoundsWindow()

        print("\n===== 汇总 =====")
        print("核心断言：\(passes) 通过 / \(failures.count) 失败")
        for failure in failures { print("  ❌ \(failure)") }
        if hazardFailures.isEmpty {
            print("隐患探针：全部通过（未复现拖拽残留风险）")
        } else {
            print("隐患探针：\(hazardFailures.count) 项复现（这是本次补测要证明的结论，不是测试写错）")
            for hazard in hazardFailures { print("  🚨 \(hazard)") }
        }

        if !failures.isEmpty {
            print("结论：❌ 核心断言未通过")
            exit(1)
        }
        if requireNoHazard && !hazardFailures.isEmpty {
            print("结论：❌ --require-no-hazard 下拖拽残留风险仍在")
            exit(1)
        }
        if hazardFailures.isEmpty {
            print("结论：✅ 核心断言 + 隐患探针全部通过")
            exit(0)
        }
        print("结论：✅ 核心断言全通过；另有 \(hazardFailures.count) 项已知隐患待裁决（退出码 2）")
        exit(2)
    }

    // MARK: 1. PanelMenuRouting 回归锁（纯逻辑，零窗口）

    /// 这张表是「哪类事件弹菜单」的唯一判据，飘一点右键就会重新变得不稳定。
    /// 这里独立于 `PanelMenuRoutingSelfTest` 再锁一遍（含新增的负例），
    /// 免得有人只改一处、另一处跟着漂。
    @MainActor private static func routingRegressionLock() {
        section("1. PanelMenuRouting 判据回归锁（纯逻辑）")
        let plain: NSEvent.ModifierFlags = []
        let control: NSEvent.ModifierFlags = .control

        // 浮窗：必须接管的
        expect(PanelMenuRouting.isMenuTrigger(type: .rightMouseDown, modifiers: plain), "浮窗 右键按下 → 接管")
        expect(PanelMenuRouting.isMenuTrigger(type: .leftMouseDown, modifiers: control), "浮窗 Control+左键按下 → 接管")
        expect(PanelMenuRouting.isMenuTrigger(type: .rightMouseDown, modifiers: control), "浮窗 Control+右键按下 → 接管")
        expect(PanelMenuRouting.isMenuTrigger(type: .rightMouseDown, modifiers: [.control, .shift, .option, .command]),
               "浮窗 多修饰键叠加的右键 → 接管")

        // 浮窗：必须放行的（左键行为、hover、抬起都不许被吃掉）
        expect(!PanelMenuRouting.isMenuTrigger(type: .leftMouseDown, modifiers: plain), "浮窗 普通左键按下 → 放行")
        expect(!PanelMenuRouting.isMenuTrigger(type: .leftMouseDown, modifiers: .command), "浮窗 Command+左键 → 放行")
        expect(!PanelMenuRouting.isMenuTrigger(type: .leftMouseDown, modifiers: .shift), "浮窗 Shift+左键 → 放行")
        expect(!PanelMenuRouting.isMenuTrigger(type: .leftMouseDragged, modifiers: plain), "浮窗 左键拖动 → 放行")
        expect(!PanelMenuRouting.isMenuTrigger(type: .leftMouseDragged, modifiers: control), "浮窗 Control+拖动 → 放行")
        expect(!PanelMenuRouting.isMenuTrigger(type: .leftMouseUp, modifiers: plain), "浮窗 左键抬起 → 放行")
        expect(!PanelMenuRouting.isMenuTrigger(type: .leftMouseUp, modifiers: control), "浮窗 Control+左键抬起 → 放行")
        expect(!PanelMenuRouting.isMenuTrigger(type: .rightMouseUp, modifiers: plain), "浮窗 右键抬起 → 放行")
        expect(!PanelMenuRouting.isMenuTrigger(type: .rightMouseDragged, modifiers: plain), "浮窗 右键拖动 → 放行")
        expect(!PanelMenuRouting.isMenuTrigger(type: .mouseMoved, modifiers: plain), "浮窗 移动 → 放行")
        expect(!PanelMenuRouting.isMenuTrigger(type: .mouseEntered, modifiers: plain), "浮窗 悬停进入 → 放行")
        expect(!PanelMenuRouting.isMenuTrigger(type: .mouseExited, modifiers: plain), "浮窗 悬停离开 → 放行")
        expect(!PanelMenuRouting.isMenuTrigger(type: .otherMouseDown, modifiers: plain), "浮窗 中键按下 → 放行")
        expect(!PanelMenuRouting.isMenuTrigger(type: .scrollWheel, modifiers: control), "浮窗 滚轮 → 放行")
        expect(!PanelMenuRouting.isMenuTrigger(type: .flagsChanged, modifiers: control), "浮窗 修饰键变化 → 放行")

        // 状态栏图标：订阅 leftMouseUp / rightMouseDown，所以 Control+左键看抬起。
        expect(PanelMenuRouting.isStatusItemMenuTrigger(type: .rightMouseDown, modifiers: plain), "图标 右键按下 → 菜单")
        expect(PanelMenuRouting.isStatusItemMenuTrigger(type: .leftMouseUp, modifiers: control), "图标 Control+左键抬起 → 菜单")
        expect(!PanelMenuRouting.isStatusItemMenuTrigger(type: .leftMouseUp, modifiers: plain), "图标 普通左键抬起 → 显隐")
        expect(!PanelMenuRouting.isStatusItemMenuTrigger(type: .leftMouseDown, modifiers: control), "图标 Control+左键按下 → 不触发")
        expect(!PanelMenuRouting.isStatusItemMenuTrigger(type: .rightMouseUp, modifiers: plain), "图标 右键抬起 → 不重复")
    }

    // MARK: 2. contentView 是否覆盖整个窗口（Q1 的实证）

    /// `handleMenuTrigger` 里那句 `bounds.contains(...)` 只有在「contentView 小于窗口」时
    /// 才会变成新的「局部不弹」来源。这里直接把生产同款窗口建出来量一遍。
    @MainActor private static func geometryCoversWholeWindow() {
        section("2. 窗口几何：contentView 是否覆盖窗口全域")
        let size = CGSize(width: 168, height: 220)
        let (panel, content, _) = makeFixture(size: size)

        expect(content.frame == CGRect(origin: .zero, size: size),
               "无边框面板的 contentView.frame = (0,0,\(Int(size.width))×\(Int(size.height)))（实测 \(content.frame)）")
        expect(panel.frame.size == size, "窗口尺寸与 contentView 尺寸一致（实测 \(panel.frame.size)）")

        // 四角 + 四边中点：都在 bounds 内（圆角只是绘制裁剪，不影响 NSView 命中）。
        let edgePoints = [
            CGPoint(x: 0.5, y: 0.5), CGPoint(x: size.width - 0.5, y: 0.5),
            CGPoint(x: 0.5, y: size.height - 0.5), CGPoint(x: size.width - 0.5, y: size.height - 0.5),
            CGPoint(x: size.width / 2, y: 0.5), CGPoint(x: size.width / 2, y: size.height - 0.5),
            CGPoint(x: 0.5, y: size.height / 2), CGPoint(x: size.width - 0.5, y: size.height / 2),
        ]
        let allInside = edgePoints.allSatisfy { content.bounds.contains(content.convert($0, from: nil)) }
        expect(allInside, "窗口内四角/四边中点都落在 contentView.bounds 内（含视觉上被圆角裁掉的角）")

        // 窗口外应当为 false（这类事件本来也不会被 sendEvent 送到本窗口）。
        let outside = [CGPoint(x: -1, y: size.height / 2), CGPoint(x: size.width + 1, y: size.height / 2),
                       CGPoint(x: size.width / 2, y: -1), CGPoint(x: size.width / 2, y: size.height + 1)]
        expect(outside.allSatisfy { !content.bounds.contains(content.convert($0, from: nil)) },
               "窗口外一像素的点不在 bounds 内（边界判据本身没有反着写）")

        print("     结论：无边框面板 + contentView 即有内容视图 ⇒ bounds == 窗口全域，"
              + "不存在「窗口内但 contentView 外」的缝隙；阴影画在窗口矩形之外，收不到事件，也不构成漏弹区。")
        panel.orderOut(nil)
    }

    // MARK: 3. handleMenuTrigger 的边界

    @MainActor private static func handleMenuTriggerBoundaries(_ recorder: MenuRecorder) {
        section("3. handleMenuTrigger 边界")
        let size = CGSize(width: 168, height: 220)
        let (panel, content, _) = makeFixture(size: size)
        func event(_ type: NSEvent.EventType, _ mods: NSEvent.ModifierFlags = [], at point: CGPoint) -> NSEvent {
            makeEvent(type, mods, at: point, in: panel)
        }
        let inside = CGPoint(x: size.width / 2, y: size.height / 2)

        func trigger(_ type: NSEvent.EventType, _ mods: NSEvent.ModifierFlags = [], at point: CGPoint) -> (Bool, Int) {
            let before = recorder.menus.count
            let handled = content.handleMenuTrigger(event(type, mods, at: point))
            return (handled, recorder.menus.count - before)
        }

        var result = trigger(.rightMouseDown, at: inside)
        expect(result.0 && result.1 == 1, "bounds 内 + 右键按下 → true 且弹出 1 次菜单（实测 handled=\(result.0) 次数=\(result.1)）")

        result = trigger(.leftMouseDown, .control, at: inside)
        expect(result.0 && result.1 == 1, "bounds 内 + Control+左键 → true 且弹出 1 次（实测 handled=\(result.0) 次数=\(result.1)）")

        result = trigger(.leftMouseDown, at: inside)
        expect(!result.0 && result.1 == 0, "bounds 内 + 普通左键 → false 且不弹（实测 handled=\(result.0) 次数=\(result.1)）")

        result = trigger(.mouseMoved, at: inside)
        expect(!result.0 && result.1 == 0, "mouseMoved → false 且不弹")
        result = trigger(.rightMouseUp, at: inside)
        expect(!result.0 && result.1 == 0, "rightMouseUp → false 且不弹（右键抬起不许重复弹）")
        result = trigger(.leftMouseUp, .control, at: inside)
        expect(!result.0 && result.1 == 0, "Control+左键抬起 → false 且不弹")
        result = trigger(.leftMouseDragged, at: inside)
        expect(!result.0 && result.1 == 0, "左键拖动 → false（拖拽不许被菜单抢走）")

        // bounds 外（同一窗口坐标系里，但越界）：必须放行，不能弹。
        let outsidePoints = [CGPoint(x: -2, y: size.height / 2), CGPoint(x: size.width + 2, y: size.height / 2),
                             CGPoint(x: size.width / 2, y: -2), CGPoint(x: size.width / 2, y: size.height + 2)]
        for point in outsidePoints {
            result = trigger(.rightMouseDown, at: point)
            expect(!result.0 && result.1 == 0, "bounds 外 \(Int(point.x)),\(Int(point.y)) + 右键 → false 且不弹")
        }

        // 关键：右键落在内容视图的按钮上（而不是背景）也必须接管。
        let buttonPoint = CGPoint(x: size.width / 2, y: 40)   // 账户行区域，普通 SwiftUI 视图之上
        result = trigger(.rightMouseDown, at: buttonPoint)
        expect(result.0 && result.1 == 1, "内容视图之上（非背景）右键 → 仍然接管，不再被 SwiftUI 吃掉")

        // 视图还没挂到窗口上：必须安静返回 false，不许崩。
        let detached = PanelContentView(
            rootView: FixtureRoot(), menuProvider: { NSMenu() }, dragDidEnd: {},
            isCompact: { true }, isRail: { true }, activateCompactTarget: { _ in })
        let detachedHandled = detached.handleMenuTrigger(event(.rightMouseDown, at: inside))
        expect(!detachedHandled, "未挂窗口的视图 → handleMenuTrigger 返回 false（不崩、不弹）")

        panel.orderOut(nil)
    }

    // MARK: 4. 连点 / 双击右键

    @MainActor private static func rapidRepeatedTrigger(_ recorder: MenuRecorder) {
        section("4. 连点右键（N 次拦截 = N 次调用，不叠菜单、不阻塞）")
        let size = CGSize(width: 168, height: 220)
        let (panel, content, _) = makeFixture(size: size)
        let point = CGPoint(x: size.width / 2, y: size.height / 2)
        let before = recorder.menus.count
        let started = Date()
        var handled = 0
        for _ in 0..<8 {
            if content.handleMenuTrigger(makeEvent(.rightMouseDown, at: point, in: panel)) { handled += 1 }
        }
        let elapsed = Date().timeIntervalSince(started)
        let popped = recorder.menus.count - before
        expect(handled == 8, "8 次连点右键全部被接管（实测 \(handled)/8）")
        expect(popped == 8, "8 次连点产生 8 次菜单调用（实测 \(popped)，说明没有提前 return 也没有丢事件）")
        expect(elapsed < 1.0, String(format: "8 次拦截耗时 %.3fs < 1s（没有阻塞）", elapsed))
        // 每次拿到的必须是新构造的菜单（makeMenu 每次重建），不是同一份被反复 set 的实例。
        let identities = Set(recorder.menus.suffix(popped).map { ObjectIdentifier($0) })
        expect(identities.count == popped, "每次弹的都是新构造的 NSMenu（\(identities.count) 个不同实例 / \(popped) 次）")
        print("     判断：菜单一旦真的弹出，NSMenu 的模态跟踪循环会接管事件队列，")
        print("           之后的右键只会「关闭」当前菜单，不会再走进 sendEvent，因此不会叠菜单。")
        panel.orderOut(nil)
    }

    // MARK: 5. Control+左键在生产路径上绕开 mouseDown（死代码的可达性）

    /// 生产路径上 `mouseDown` 里的 Control 分支被 `sendEvent` 先一步截走。
    /// 这里证明两件事：
    ///   a) 走窗口 sendEvent 时，Control+左键确实不会进入 `mouseDown` 的拖拽分支；
    ///   b) 直接调用 `mouseDown`（自测 / 负向对照路径）时那条分支仍然可用 —— 语义只有一处定义。
    @MainActor private static func controlLeftBypassesMouseDown(_ recorder: MenuRecorder) {
        section("5. Control+左键：生产路径绕开 mouseDown 的分支")
        let size = CGSize(width: 168, height: 220)
        let (panel, content, drags) = makeFixture(size: size)
        let bodyPoint = CGPoint(x: size.width / 2, y: 60)

        // a) 窗口层截获：菜单弹 1 次，且没有把这次按下变成拖拽起点。
        let before = recorder.menus.count
        PanelEventProbe.install(makeEvent(.leftMouseDown, .control, at: bodyPoint, in: panel))
        panel.sendEvent(makeEvent(.leftMouseDown, .control, at: bodyPoint, in: panel))
        PanelEventProbe.clear()
        expect(recorder.menus.count - before == 1, "窗口 sendEvent(Control+左键) → 菜单 1 次（实测 \(recorder.menus.count - before)）")

        // 拖拽起点没被建立：装成左键按下时 hitTest 不该把事件收归容器（竖条非拖拽区）。
        PanelEventProbe.install(makeEvent(.leftMouseDown, at: bodyPoint, in: panel))
        let hit = content.hitTest(bodyPoint)
        PanelEventProbe.clear()
        expect(hit !== content, "Control+左键之后没有残留拖拽状态（非拖拽区 hitTest 未收归容器）")

        // b) 直接调用处理器：分支仍在，说明「Control+左键 = 右键」只在这一处定义。
        let directBefore = recorder.menus.count
        content.mouseDown(with: makeEvent(.leftMouseDown, .control, at: bodyPoint, in: panel))
        expect(recorder.menus.count - directBefore == 1,
               "直接调用 mouseDown(Control+左键) 仍然弹菜单（自测/负向对照依赖这条分支）")
        expect(drags() == 0, "上述两条路径都没有触发 dragDidEnd（实测 \(drags()) 次）")
        panel.orderOut(nil)
        print("     说明：仓库内没有其它调用方直接给 mouseDown 传 Control 事件"
              + "（MiniLayoutSnapshots 只传普通左键），因此这条分支在生产路径上是死代码，删掉不会改行为。")
    }

    // MARK: 6. 拖拽中被右键打断（本次补测的核心隐患探针）

    /// 推演：鼠标在 9 pt 拖拽条上按下 → `pointerTracking` 建立 → 拖动中用户按右键
    /// → `sendEvent` 先拦走并弹菜单（模态跟踪）→ 左键抬起被菜单吃掉，`mouseUp` 永远不回来
    /// → `pointerTracking` / `dragWindowOrigin` / `trackingCompact` 没有收尾。
    /// 竖条形态下 `hitTest` 的 `pointerTracking != nil` 会把之后的左键按下**收归容器**，
    /// 于是下一次点击账户行既不能打开账户，还会用**上一次拖拽的起点**重算窗口位置。
    @MainActor private static func dragInterruptedByRightClick(_ recorder: MenuRecorder) {
        section("6. 拖拽中右键：状态是否收尾（隐患探针）")
        let size = CGSize(width: 168, height: 220)
        let (panel, content, drags) = makeFixture(size: size)
        let start = dragPoint(in: content)
        let originBeforeDrag = panel.frame.origin

        // 1) 在拖拽条上按下 → 建立 pointerTracking
        content.mouseDown(with: makeEvent(.leftMouseDown, at: start, in: panel))
        // 2) 拖 20 pt → 窗口跟着动，isDragging = true
        let dragEnd = CGPoint(x: start.x, y: start.y - 20)
        content.mouseDragged(with: makeEvent(.leftMouseDragged, at: dragEnd, in: panel))
        let originAfterDrag = panel.frame.origin
        expect(originAfterDrag != originBeforeDrag,
               "拖拽成立：窗口从 \(originBeforeDrag) 移到 \(originAfterDrag)")

        // 3) 拖动中按右键（真实路径：窗口 sendEvent → interceptMenuTrigger）
        let before = recorder.menus.count
        panel.sendEvent(makeEvent(.rightMouseDown, at: dragEnd, in: panel))
        expect(recorder.menus.count - before == 1, "拖拽中右键被窗口层接管并弹菜单 1 次")

        // 4) 探针 A：菜单关掉之后，一次落在账户行上的左键按下不该被容器收走。
        let bodyPoint = CGPoint(x: size.width / 2, y: 60)
        PanelEventProbe.install(makeEvent(.leftMouseDown, at: bodyPoint, in: panel))
        let bodyHit = content.hitTest(bodyPoint)
        PanelEventProbe.clear()
        expectNoHazard(bodyHit !== content,
                       "拖拽被打断后，账户行上的左键 hitTest 不应被残留 pointerTracking 收归容器",
                       evidence: "hitTest 返回 \(bodyHit.map { String(describing: type(of: $0)) } ?? "nil")"
                           + "（容器本体 = \(String(describing: type(of: content)))）")

        // 5) 探针 B：用户下一次点账户行 —— mouseDown 不会重置状态（竖条非拖拽区只走 super.mouseDown），
        //    紧接着的 mouseUp 就会拿**上一条拖拽**的起点重算窗口位置，并触发 dragDidEnd。
        let originBeforeOrphanUp = panel.frame.origin
        let dragsBeforeOrphanUp = drags()
        content.mouseDown(with: makeEvent(.leftMouseDown, at: bodyPoint, in: panel))
        content.mouseUp(with: makeEvent(.leftMouseUp, at: bodyPoint, in: panel))
        expectNoHazard(panel.frame.origin == originBeforeOrphanUp,
                       "下一次点击账户行不得移动窗口",
                       evidence: "窗口从 \(originBeforeOrphanUp) 跳到 \(panel.frame.origin)")
        expectNoHazard(drags() == dragsBeforeOrphanUp,
                       "下一次点击账户行不得触发 dragDidEnd（生产里它会写 UserDefaults 的窗口位置）",
                       evidence: "dragDidEnd 被调用 \(drags() - dragsBeforeOrphanUp) 次")

        if !hazardFailures.isEmpty {
            print("     影响面：竖条 / 展开页（只有拖拽条可拖的形态）里用户「拖窗口时误按右键」→")
            print("             下一次点击账户行既点不开账户，还会把窗口瞬移到按上一条拖拽起点算出的位置，")
            print("             并把该坐标写进 UserDefaults（saveDraggedPosition）。")
            print("             横条形态（isCompact 全条可拖）同样残留状态，但 hitTest 本来就收归容器，")
            print("             下一次 mouseDown 会重建状态，表现只是首次点击被吞、不会跳位。")
        }
        panel.orderOut(nil)
    }

    // MARK: 7. 闭包是否持有视图（保留环）

    /// 建一个面板 + 内容视图，按生产的方式接 `interceptMenuTrigger`（或不接），
    /// 关掉窗口、丢掉所有强引用，看面板与视图能不能一起释放。
    ///
    /// 要的结论是「面板 → 闭包 → 面板」这种自持环不存在：若闭包强持有了面板，
    /// 面板永远不会释放，视图也就跟着一起泄漏。
    ///
    /// 必须先跑对照组（不接闭包）：AppKit 会把新建的窗口挂进 `NSApp.windows`，
    /// 不 `close()` 的话连对照组都释放不掉，那就不能拿它判保留环。
    @MainActor private static func releasedAfterTeardown(wireClosure: Bool) -> (panel: Bool, content: Bool) {
        weak var weakPanel: NSPanel?
        weak var weakContent: PanelContentView<FixtureRoot>?
        autoreleasepool {
            let panel = EnergyFloatingPanel(
                contentRect: CGRect(x: 0, y: 0, width: 168, height: 220),
                styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            panel.isReleasedWhenClosed = false
            let content = PanelContentView(
                rootView: FixtureRoot(), menuProvider: { NSMenu() }, dragDidEnd: {},
                isCompact: { true }, isRail: { true }, activateCompactTarget: { _ in })
            panel.contentView = content
            if wireClosure {
                // 与生产完全一致的接法（EnergyPanelController init 里就是这么接的）
                panel.interceptMenuTrigger = { [weak content] event in
                    content?.handleMenuTrigger(event) ?? false
                }
            }
            weakPanel = panel
            weakContent = content
            panel.close()
        }
        for _ in 0..<8 {
            autoreleasepool { RunLoop.main.run(until: Date().addingTimeInterval(0.02)) }
        }
        return (weakPanel == nil, weakContent == nil)
    }

    @MainActor private static func closureDoesNotRetainContentView() {
        section("7. interceptMenuTrigger 弱捕获：不构成保留环")
        let control = releasedAfterTeardown(wireClosure: false)
        let wired = releasedAfterTeardown(wireClosure: true)
        print("     对照组（不接闭包）：面板释放=\(control.panel) 视图释放=\(control.content)")
        print("     接生产同款闭包：面板释放=\(wired.panel) 视图释放=\(wired.content)")
        if !control.panel || !control.content {
            print("     UNVERIFIED  对照组在本环境里也释放不掉（AppKit/SwiftUI 另有持有），"
                  + "这一条无法判定，不做结论。")
            print("     静态结论（可作依据）：闭包是 `{ [weak contentView] event in ... }`，"
                  + "weak 捕获不可能构成保留环；面板对 contentView 的强持有由 contentView 属性本身提供，"
                  + "面板释放即释放。")
            return
        }
        expect(wired.panel, "接上 interceptMenuTrigger 后面板仍能释放（闭包没有强持有 panel）")
        expect(wired.content, "视图跟着面板一起释放（面板 → 闭包 → 视图 不存在保留环）")
        if wired.panel && wired.content {
            print("     结论：闭包只弱持有 contentView；面板释放后视图一并释放，无环。")
        }
    }

    // MARK: 8. 尺寸动画期间的 bounds 判据（`bounds.contains` 的第二个怀疑点）

    /// `resize(for:)` 用 `NSAnimationContext` 做 0.28s 的窗口尺寸动画。
    /// 如果动画期间 contentView 的 bounds 比窗口**小**，那么「用户此刻看得见、能点到的区域」
    /// 会被 `handleMenuTrigger` 里的 `bounds.contains` 判成界外 → 右键不弹，
    /// 这就成了新的「短时间内局部不弹」来源。这里实测收缩（展开页 → Mini）与放大两个方向。
    @MainActor private static func resizeAnimationBoundsWindow() {
        section("8. 尺寸动画期间 bounds 判据是否误判")
        let origin = CGPoint(x: -30_000, y: -30_000)
        let small = CGSize(width: 200, height: 120)
        let big = CGSize(width: 420, height: 120)
        let (panel, content, _) = makeFixture(size: small)
        panel.setFrame(CGRect(origin: origin, size: small), display: false)
        content.layoutSubtreeIfNeeded()

        func sampleAnimation(from: CGSize, to: CGSize) -> [(window: CGFloat, bounds: CGFloat)] {
            panel.setFrame(CGRect(origin: origin, size: from), display: false)
            content.layoutSubtreeIfNeeded()
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.28
                context.allowsImplicitAnimation = true
                panel.animator().setFrame(CGRect(origin: origin, size: to), display: false)
            }
            var samples: [(CGFloat, CGFloat)] = []
            for _ in 0..<14 {
                RunLoop.main.run(until: Date().addingTimeInterval(0.02))
                samples.append((panel.frame.width, content.bounds.width))
            }
            // 收尾：动画结束后的稳态值不该被下一段继承。
            panel.setFrame(CGRect(origin: origin, size: to), display: false)
            content.layoutSubtreeIfNeeded()
            return samples
        }

        func describe(_ samples: [(window: CGFloat, bounds: CGFloat)]) -> String {
            samples.map { String(format: "%.0f/%.0f", $0.window, $0.bounds) }.joined(separator: " ")
        }

        for (label, from, to) in [("收缩 420→200", big, small), ("放大 200→420", small, big)] {
            let samples = sampleAnimation(from: from, to: to)
            let animated = samples.contains { abs($0.window - from.width) > 1 && abs($0.window - to.width) > 1 }
            print("     \(label) 采样（窗口宽/contentView 宽）：\(describe(samples))")
            guard animated else {
                print("     UNVERIFIED  \(label) 的窗口尺寸动画在本环境里没跑起来，不做结论。")
                continue
            }
            // 「窗口内但 contentView 外」的缝隙：窗口比 bounds 宽多少。
            let worstGap = samples.map { $0.window - $0.bounds }.max() ?? 0
            if worstGap <= 1 {
                expect(true, "\(label)：动画全程 contentView 宽度 ≥ 窗口宽度，不存在窗口内但 bounds 外的区域")
            } else {
                // 直接取最吃亏的那一帧，验证「此刻右端可见区域的右键确实会被拒」。
                if let frame = samples.max(by: { ($0.window - $0.bounds) < ($1.window - $1.bounds) }) {
                    let point = CGPoint(x: frame.window - 4, y: 60)
                    let inside = content.bounds.contains(content.convert(point, from: nil))
                    expectNoHazard(inside,
                                   "\(label)：动画中仍可见的右端区域也必须在 bounds 内（缺口最大 \(Int(worstGap)) pt）",
                                   evidence: "该帧窗口宽 \(Int(frame.window)) / contentView 宽 \(Int(frame.bounds))，"
                                       + "点 \(Int(point.x)) 判为界外 → 这一帧的右键会被 handleMenuTrigger 拒掉")
                }
            }
        }
        panel.orderOut(nil)
    }
}
