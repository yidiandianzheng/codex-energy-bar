import AppKit

/// 右键 / Control+左键的事件路由回归。
/// 只断言「哪类事件该由浮窗容器接管去弹菜单」这张表，不真的弹菜单（弹菜单会阻塞主线程）。
@MainActor enum PanelMenuRoutingSelfTest {
    static func check(into failures: inout [String]) {
        func expect(_ value: Bool, _ text: String) { if !value { failures.append("panel-menu-routing: " + text) } }
        let plain = NSEvent.ModifierFlags()
        let control: NSEvent.ModifierFlags = .control

        for origin in [-1710.0, 0, 2560] {
            let visible = CGRect(x: origin, y: 80, width: 1710, height: 1000)
            for width in [76.0, 168] {
                for x in [visible.minX, visible.maxX - width] {
                    let rail = CGRect(x: x, y: 100, width: width, height: 262)
                    guard let menuX = PanelMenuRouting.menuLeft(rail: rail, visible: visible, width: 320) else {
                        failures.append("贴边右键菜单未找到可用位置"); continue
                    }
                    let menu = CGRect(x: menuX, y: 100, width: 320, height: 720)
                    expect(visible.contains(menu) && !rail.intersects(menu), "菜单留在侧栏所在屏幕且不盖住侧栏")
                }
            }
        }

        // 浮窗：右键按下与 Control+左键按下都要接管。
        expect(PanelMenuRouting.isMenuTrigger(type: .rightMouseDown, modifiers: plain), "右键按下弹菜单")
        expect(PanelMenuRouting.isMenuTrigger(type: .leftMouseDown, modifiers: control), "Control+左键弹菜单")
        // 左键普通点击、拖动、悬停、鼠标离开都必须原样交回 SwiftUI，否则按钮和 hover 会坏。
        expect(!PanelMenuRouting.isMenuTrigger(type: .leftMouseDown, modifiers: plain), "普通左键不接管")
        expect(!PanelMenuRouting.isMenuTrigger(type: .leftMouseDragged, modifiers: plain), "左键拖动不接管")
        expect(!PanelMenuRouting.isMenuTrigger(type: .leftMouseUp, modifiers: plain), "左键抬起不接管")
        expect(!PanelMenuRouting.isMenuTrigger(type: .mouseMoved, modifiers: plain), "移动不接管")
        expect(!PanelMenuRouting.isMenuTrigger(type: .mouseEntered, modifiers: plain), "悬停进入不接管")
        expect(!PanelMenuRouting.isMenuTrigger(type: .mouseExited, modifiers: plain), "悬停离开不接管")
        expect(!PanelMenuRouting.isMenuTrigger(type: .rightMouseUp, modifiers: plain), "右键抬起不接管")
        expect(!PanelMenuRouting.isMenuTrigger(type: .leftMouseUp, modifiers: control), "Control+左键抬起不接管")

        // 状态栏图标：订阅的是 leftMouseUp / rightMouseDown，所以 Control+左键看抬起。
        expect(PanelMenuRouting.isStatusItemMenuTrigger(type: .rightMouseDown, modifiers: plain), "图标右键弹菜单")
        expect(PanelMenuRouting.isStatusItemMenuTrigger(type: .leftMouseUp, modifiers: control), "图标 Control+左键弹菜单")
        expect(!PanelMenuRouting.isStatusItemMenuTrigger(type: .leftMouseUp, modifiers: plain), "图标普通左键仍是显隐")
        expect(!PanelMenuRouting.isStatusItemMenuTrigger(type: .leftMouseDown, modifiers: plain), "图标左键按下不触发")
        expect(!PanelMenuRouting.isStatusItemMenuTrigger(type: .rightMouseUp, modifiers: plain), "图标右键抬起不重复触发")
    }
}
