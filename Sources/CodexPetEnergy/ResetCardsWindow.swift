import AppKit
import SwiftUI

/// A read-only, on-demand card window. It can coexist with the running monitor.
@MainActor
final class ResetCardsWindow: NSObject, NSApplicationDelegate, ObservableObject {
    @Published private(set) var summary: RateLimitResetCreditsSummary?
    @Published private(set) var loading = false
    private let client = CodexRateLimitClient()
    private var window: NSWindow?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let window = NSWindow(contentViewController: NSHostingController(rootView: ResetCardsView(model: self)))
        window.title = "Codex 重置卡"
        window.styleMask = [.titled, .closable, .resizable]
        window.setContentSize(NSSize(width: 300, height: 230))
        window.center()
        window.isReleasedWhenClosed = false
        self.window = window
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        client.onSnapshot = { [weak self] snapshot in self?.finish(snapshot.rateLimitResetCredits) }
        client.onUnavailable = { [weak self] in self?.finish(nil) }
        refresh()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
    func applicationWillTerminate(_ notification: Notification) { client.stop() }

    func refresh() {
        guard !loading else { return }
        loading = true
        client.start()
    }

    private func finish(_ newValue: RateLimitResetCreditsSummary?) {
        guard loading else { return }
        summary = newValue
        loading = false
        client.stop()
    }
}

private struct ResetCardsView: View {
    @ObservedObject var model: ResetCardsWindow

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Codex").font(EnergyTypography.Detail.section)
                Spacer()
                Text(model.summary?.availableCountText.map { "可用 " + $0 } ?? (model.loading ? "读取中…" : "数量待核"))
                Button("刷新", action: model.refresh).disabled(model.loading)
            }
            Divider()
            if !model.loading {
                TimelineView(.periodic(from: .now, by: 60)) { clock in
                    let cards = ResetCreditRailCards(summary: model.summary, now: clock.date)
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 8) {
                            ForEach(0..<cards.count, id: \.self) { index in
                                let info = cards.info(at: index)
                                HStack {
                                    Text((model.summary?.availableCount ?? 0) > 0 ? "重置卡 " + String(index + 1) + "/" + String(cards.count) : "重置卡")
                                    Spacer()
                                    Text(info.text).foregroundStyle(info.urgent ? EnergyVisualStyle.expiryUrgent : Color.secondary)
                                }.help(info.detail)
                            }
                        }.padding(.vertical, 3)
                    }
                }
            }
            Spacer(minLength: 0)
        }.padding(14).font(EnergyTypography.Detail.body).frame(minWidth: 260, minHeight: 120)
    }
}
