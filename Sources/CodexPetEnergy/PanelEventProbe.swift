import AppKit

/// 右键验证用的两个「接缝」。两者都不改变生产行为：默认实现就是原来那一行调用，
/// 只有 `--right-click-self-test` 会在自己进程里把它们换成记录器。
///
/// 为什么需要它们（本机实测，2026-11-21）：
///   进程内合成事件 `window.sendEvent(NSEvent.mouseEvent(with: .rightMouseDown …))`
///   能正常走完 `hitTest` → `rightMouseDown` 这条路，但 AppKit **不会**为它设置
///   `NSApp.currentEvent`（真实队列事件才会设置）。`hitTest` 又只能读 `NSApp.currentEvent`
///   来判断「这次是不是右键」，于是右键路由在纯进程内测试里永远看不到事件。
///   `PanelEventProbe` 就是给这一处补一个兜底来源：真实事件优先，取不到时才用自测
///   临时装进来的合成事件。生产代码从不写入，行为与之前一字不差。
@MainActor
enum PanelEventProbe {
    /// 自测装入的合成事件；生产路径恒为 nil。
    private(set) static var synthetic: NSEvent?

    static func install(_ event: NSEvent?) { synthetic = event }
    static func clear() { synthetic = nil }

    /// 取「当前正在处理的事件」：真实事件优先，其次才是自测装入的合成事件。
    static func current() -> NSEvent? { NSApp.currentEvent ?? synthetic }
}

/// 「把菜单弹出来」这一步单独包一层，默认实现与原来完全一致（同样的方法、同样的参数）。
/// 自测把这两个函数换成记录器，就能在不移动光标、不注入系统事件、不在桌面真的弹出菜单的
/// 前提下断言：右键这条路径确实走到了「弹菜单」这一行，而且拿到的是哪一份菜单。
@MainActor
enum PanelMenuPresenter {
    /// 浮窗内右键 / 状态栏图标右键：跟随点击位置的上下文菜单。
    static var popUp: (_ menu: NSMenu, _ event: NSEvent, _ view: NSView) -> Void = { menu, event, view in
        NSMenu.popUpContextMenu(menu, with: event, for: view)
    }

    /// 用屏幕坐标独立弹出，避免系统将菜单与非激活浮窗编入同一窗口组。
    static var popUpAt: (_ menu: NSMenu, _ point: CGPoint, _ view: NSView) -> Void = { menu, point, view in
        guard let window = view.window else { return }
        let screenPoint = window.convertPoint(toScreen: view.convert(point, to: nil))
        menu.popUp(positioning: nil, at: screenPoint, in: nil)
    }
}
