import AppKit

/// 独立手动回归。会短暂显示测试侧栏和原生菜单，不移动鼠标，不发系统点击。
/// 运行 scripts/test-native-rail-menu.sh。用测试菜单代理包裹真实弹出函数，保留 AppKit 的事件跟踪。
@main @MainActor
struct NativeRailMenuTests {
    static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        let suite = "compute-ring.native-menu." + UUID().uuidString
        let preferences = UserDefaults(suiteName: suite)!
        defer { preferences.removePersistentDomain(forName: suite) }
        let store = EnergyStore(defaults: preferences, startsTimers: false,
                                nightWatch: NightWatchController(installRecoveryShortcut: false))
        let controller = EnergyPanelController(store: store, refreshBalances: {}, refreshData: {})
        controller.rcTestHideStatusItem()
        guard let panel = controller.rcTestPanel, let screen = NSScreen.screens.first else {
            fatalError("需要登录图形桌面")
        }
        let original = PanelMenuPresenter.popUpAt
        defer { PanelMenuPresenter.popUpAt = original }
        for mini in [true, false] {
            controller.rcTestSetPage(form: .rail, mode: .compact)
            store.setRailCondensed(mini)
            let size = store.railLayout(screenHeight: screen.visibleFrame.height).size
            panel.setFrame(CGRect(x: screen.visibleFrame.minX, y: screen.visibleFrame.midY - size.height / 2,
                                  width: size.width, height: size.height), display: true)
            panel.orderFrontRegardless()
            RunLoop.main.run(until: Date().addingTimeInterval(0.4))
            let frame = panel.frame
            let point = CGPoint(x: frame.width / 2, y: frame.height / 2)
            func event(_ type: NSEvent.EventType) -> NSEvent {
                RightClickSelfTest.makeEvent(type, [], point, windowNumber: panel.windowNumber)
            }
            for loseWindow in [false, true] {
                var tracked = false
                var stayedOnScreen = false
                PanelMenuPresenter.popUpAt = { menu, position, view in
                    // 自测时禁用所有操作，避免真人偶然碰到菜单导致实际待命、休眠或退出。
                    menu.autoenablesItems = false
                    for item in menu.items { item.isEnabled = false }
                    let up = event(.rightMouseUp)
                    let release = Timer(timeInterval: 0.07, repeats: false) { _ in
                        MainActor.assumeIsolated { app.postEvent(up, atStart: true) }
                    }
                    let verify = Timer(timeInterval: 0.55, repeats: false) { _ in
                        MainActor.assumeIsolated {
                            tracked = true
                            stayedOnScreen = controller.windowOnScreen(panel)
                            if loseWindow { panel.orderOut(nil) }
                            menu.cancelTracking()
                        }
                    }
                    RunLoop.main.add(release, forMode: .eventTracking)
                    RunLoop.main.add(verify, forMode: .eventTracking)
                    original(menu, position, view)
                    release.invalidate()
                    verify.invalidate()
                }
                app.sendEvent(event(.rightMouseDown))
                RunLoop.main.run(until: Date().addingTimeInterval(0.45))
                let restored = controller.windowOnScreen(panel)
                print("mini=\(mini) injectedLoss=\(loseWindow) tracked=\(tracked) during=\(stayedOnScreen) after=\(restored)")
                precondition(tracked && stayedOnScreen && restored && panel.isVisible && frame == panel.frame)
            }
        }
    }
}
