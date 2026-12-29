import AppKit
import SwiftUI

/// 哪些鼠标事件必须由 PanelContentView 接管、用来弹「更多」那份菜单。
/// 规则单独放这里（而不是留在视图里），是为了让 `--self-test` 能直接断言这张表，
/// 不必真的把菜单弹出来阻塞测试。
enum PanelMenuRouting {
    static func menuLeft(rail: CGRect, visible: CGRect, width: CGFloat) -> CGFloat? {
        let right = rail.maxX + 8
        let left = rail.minX - width - 8
        if rail.midX <= visible.midX && right + width <= visible.maxX { return right }
        if left >= visible.minX { return left }
        return right + width <= visible.maxX ? right : nil
    }

    /// 浮窗内：右键按下、Control+左键按下。
    static func isMenuTrigger(type: NSEvent.EventType, modifiers: NSEvent.ModifierFlags) -> Bool {
        switch type {
        case .rightMouseDown: return true
        case .leftMouseDown: return modifiers.contains(.control)
        default: return false
        }
    }

    /// 状态栏图标：init 里只订阅了 `leftMouseUp / rightMouseDown`，
    /// 所以右键看按下事件，Control+左键看抬起事件。
    static func isStatusItemMenuTrigger(type: NSEvent.EventType, modifiers: NSEvent.ModifierFlags) -> Bool {
        switch type {
        case .rightMouseDown: return true
        case .leftMouseUp: return modifiers.contains(.control)
        default: return false
        }
    }
}

final class PanelContentView<Content: View>: NSView {
    private let hostingView: NSHostingView<Content>
    private let menuProvider: () -> NSMenu
    private let dragDidEnd: () -> Void
    private let isCompact: () -> Bool
    private let isRail: () -> Bool
    private let activateCompactTarget: (CompactActionTarget) -> Void
    private var pointerTracking: CompactPointerTracking?
    private var dragWindowOrigin: CGPoint = .zero
    private var trackingCompact = false
    var railPointerChanged: ((Bool) -> Void)?

    override func mouseEntered(with event: NSEvent) {
        if isRail() { railPointerChanged?(true) }
    }

    override func mouseExited(with event: NSEvent) {
        if isRail() { railPointerChanged?(false) }
    }

    init(
        rootView: Content,
        menuProvider: @escaping () -> NSMenu,
        dragDidEnd: @escaping () -> Void,
        isCompact: @escaping () -> Bool,
        isRail: @escaping () -> Bool,
        activateCompactTarget: @escaping (CompactActionTarget) -> Void
    ) {
        hostingView = NSHostingView(rootView: rootView)
        self.menuProvider = menuProvider
        self.dragDidEnd = dragDidEnd
        self.isCompact = isCompact
        self.isRail = isRail
        self.activateCompactTarget = activateCompactTarget
        super.init(frame: .zero)
        addSubview(hostingView)
        // 只监听浮窗边界，不安装全局鼠标监听。非激活浮窗也能收到移入事件。
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.inVisibleRect, .activeAlways,
            .mouseEnteredAndExited, .enabledDuringMouseDrag], owner: self, userInfo: nil))
    }

    @MainActor required init?(coder: NSCoder) {
        return nil
    }

    override func layout() {
        super.layout()
        hostingView.frame = bounds
    }

    /// External commands arrive outside an AppKit input event; flush the hosting graph too.
    func refreshHostedContent() {
        hostingView.rootView = hostingView.rootView
        hostingView.needsLayout = true
        hostingView.layoutSubtreeIfNeeded()
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    /// 菜单触发事件的接管入口，由浮窗窗口在 `sendEvent(_:)` 里调用（见 `EnergyFloatingPanel`）。
    ///
    /// 判据**全部来自传进来的这个事件对象**，不读 `NSApp.currentEvent`，也不依赖任何探针：
    /// `hitTest` 会被 AppKit 与 SwiftUI（布局、hover 追踪、光标更新、无障碍树构建）在
    /// 事件分发之外反复调用，那里猜「当前事件」必然时对时错 —— 猜错一次，右键就被交给
    /// SwiftUI 子视图（按钮 / ScrollView / TimelineView）吃掉，`rightMouseDown` 收不到，
    /// 菜单根本不弹，这就是「右键很不稳定、同一位置有时弹有时不弹」的根因。
    ///
    /// 返回 true 表示事件已归菜单、窗口不必再下发（SwiftUI 也就没有机会吞掉它）。
    @discardableResult
    func handleMenuTrigger(_ event: NSEvent) -> Bool {
        guard PanelMenuRouting.isMenuTrigger(type: event.type, modifiers: event.modifierFlags) else { return false }
        guard window != nil, bounds.contains(convert(event.locationInWindow, from: nil)) else { return false }
        // 菜单是模态的：它一旦弹出来就接管事件队列，左键抬起再也回不到 mouseUp，
        // 所以上一条还没收尾的左键拖拽必须在这里结账，否则状态滞留（见 endInterruptedDrag）。
        endInterruptedDrag()
        rightMouseDown(with: event)
        return true
    }

    /// 左键拖拽被菜单触发事件打断时的收尾：把上一条拖拽当成「正常结束」。
    ///
    /// `pointerTracking` / `trackingCompact` 的唯一清理点原本只有 `mouseUp`。而 `rightMouseDown`
    /// 里的菜单会进入 NSMenu 的模态跟踪循环接管事件队列，左键抬起永远到不了 `mouseUp`，
    /// 三个状态（`pointerTracking` / `dragWindowOrigin` / `trackingCompact`）就全滞留：
    ///   1. 竖条形态下 `hitTest` 的 `pointerTracking != nil` 会把之后**每一次**左键按下收归容器，
    ///      账户行从此既点不开账户、也进不了 SwiftUI；
    ///   2. 下一次点击的 `mouseUp` 拿上一条拖拽的起点重算窗口位置，窗口会瞬移；
    ///   3. 顺带 `dragDidEnd()` 把那个错误坐标写进 UserDefaults（`saveDraggedPosition`）。
    ///
    /// 口径与 `mouseUp` 一致：只按下没移动过（`isDragging == false`）不调 `dragDidEnd()`；
    /// 真拖过就按「用户拖到的位置」收尾并持久化，贴边吸附照旧。
    /// `trackingCompact` 只在 `pointerTracking != nil` 时被 `mouseDragged` / `mouseUp` 读取，
    /// 这里与 `pointerTracking` 一起清掉即可，不会把形态判断搞反。
    private func endInterruptedDrag() {
        guard let tracking = pointerTracking else { return }
        pointerTracking = nil
        trackingCompact = false
        if tracking.isDragging { dragDidEnd() }
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        guard let hit = super.hitTest(point) else { return nil }
        // 这里只剩「左键拖动交给本视图」这一条既有分支：其余事件（hover、help、无障碍路由、
        // 左键点击控件、右键与 Control+左键）一律交还给 SwiftUI 子视图。
        // 右键 / Control+左键不再在这里判断 —— 它们由窗口层按事件对象拦截，见 handleMenuTrigger。
        if let type = PanelEventProbe.current()?.type,
           [.leftMouseDown, .leftMouseDragged, .leftMouseUp].contains(type),
           tracksDrag(inHeader: isHeaderDragPoint(convert(point, from: superview))) || pointerTracking != nil {
            return self
        }
        return hit
    }

    override func mouseDown(with event: NSEvent) {
        // Control+左键与右键等价。生产路径上窗口层已经先一步把这类事件拦走（handleMenuTrigger），
        // 这里保留同一条分支：既兜住直接调用处理器的情况（自测 / 负向对照），
        // 也让「Control+左键 = 右键」这个语义只在这一个地方定义。
        if event.modifierFlags.contains(.control) {
            rightMouseDown(with: event)
            return
        }
        if let window,
           tracksDrag(inHeader: isHeaderDragPoint(convert(event.locationInWindow, from: nil))) {
            trackingCompact = isCompact()
            pointerTracking = CompactPointerTracking(
                start: window.convertPoint(toScreen: event.locationInWindow),
                target: trackingCompact ? compactTarget(at: event.locationInWindow) : nil)
            dragWindowOrigin = window.frame.origin
            return
        }
        super.mouseDown(with: event)
    }

    /// 横条整条都可拖（原行为）；竖条只有顶部拖拽条可拖，账户行留给按钮点击。
    private func tracksDrag(inHeader: Bool) -> Bool {
        if isRail() && isCompact() { return inHeader }
        return isCompact() || inHeader
    }

    override func mouseDragged(with event: NSEvent) {
        guard var tracking = pointerTracking, let window else {
            super.mouseDragged(with: event)
            return
        }
        guard isCompact() == trackingCompact else { pointerTracking = nil; return }
        let point = window.convertPoint(toScreen: event.locationInWindow)
        tracking.update(to: point)
        pointerTracking = tracking
        if tracking.isDragging {
            window.setFrameOrigin(CGPoint(x: dragWindowOrigin.x + point.x - tracking.start.x,
                                          y: dragWindowOrigin.y + point.y - tracking.start.y))
        }
    }

    override func mouseUp(with event: NSEvent) {
        guard var tracking = pointerTracking, let window else {
            super.mouseUp(with: event)
            return
        }
        pointerTracking = nil
        guard isCompact() == trackingCompact else { return }
        let point = window.convertPoint(toScreen: event.locationInWindow)
        let target = tracking.finish(at: point, target: trackingCompact ? compactTarget(at: event.locationInWindow) : nil)
        if tracking.isDragging {
            window.setFrameOrigin(CGPoint(x: dragWindowOrigin.x + point.x - tracking.start.x,
                                          y: dragWindowOrigin.y + point.y - tracking.start.y))
            dragDidEnd()
        } else if let target {
            activateCompactTarget(target)
        }
    }

    private func compactTarget(at windowPoint: CGPoint) -> CompactActionTarget? {
        func find(in view: NSView) -> CompactActionTarget? {
            guard !view.isHidden else { return nil }
            if let region = view as? CompactActionRegionView,
               region.bounds.contains(region.convert(windowPoint, from: nil)) {
                return region.target
            }
            return view.subviews.lazy.compactMap { find(in: $0) }.first
        }
        return find(in: hostingView)
    }

    override func rightMouseDown(with event: NSEvent) {
        let menu = menuProvider()
        // 贴边窄条比菜单更窄。尽量让菜单出现在内侧空白处，整条始终可见。
        if isRail(), let window {
            var point = event.locationInWindow
            if let screen = window.screen,
               let x = PanelMenuRouting.menuLeft(rail: window.frame, visible: screen.visibleFrame,
                                                width: menu.size.width) {
                point.x = x - window.frame.minX
            }
            PanelMenuPresenter.popUpAt(menu, convert(point, from: nil), self)
        } else {
            PanelMenuPresenter.popUp(menu, event, self)
        }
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
