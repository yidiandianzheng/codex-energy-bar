import AppKit

final class EnergyFloatingPanel: NSPanel {
    var collapse: (() -> Void)?

    /// 菜单触发事件（右键按下 / Control+左键按下）的拦截入口，由 `EnergyPanelController`
    /// 接到 `PanelContentView.handleMenuTrigger(_:)` 上。
    ///
    /// 返回 true 表示这次事件已归菜单，窗口不再下发 —— SwiftUI 子视图也就没有机会把它吃掉。
    /// 返回 false 时窗口完全按原逻辑派发（左键点击控件、拖动、hover 全部不受影响）。
    var interceptMenuTrigger: ((NSEvent) -> Bool)?

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
    override func cancelOperation(_ sender: Any?) { collapse?() }
    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 { collapse?() } else { super.keyDown(with: event) }
    }

    /// 「哪类事件该弹菜单」只在事件对象可见的地方判定 —— 也就是这里。
    ///
    /// 1.5.20 及之前是在 `PanelContentView.hitTest` 里读 `NSApp.currentEvent` 猜「这次是不是右键」。
    /// 但 `hitTest` 会被 AppKit 与 SwiftUI（布局、hover 追踪、光标更新、无障碍树构建）
    /// 在事件分发之外反复调用，`NSApp.currentEvent` 在那些调用里根本不是本次鼠标按下；
    /// 猜成 false 就把右键交给 SwiftUI 子视图，`rightMouseDown` 永远收不到 → 菜单根本不弹。
    /// 现在判据只有「本方法收到的这个 event」，不存在猜错的可能，也不依赖任何测试化探针。
    override func sendEvent(_ event: NSEvent) {
        if let interceptMenuTrigger, interceptMenuTrigger(event) { return }
        super.sendEvent(event)
    }
}
