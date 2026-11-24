import AppKit
import SwiftUI

struct EnergyPanelView: View {
    @ObservedObject var store: EnergyStore
    let refresh: () -> Void
    let showMore: () -> Void
    /// 侧边条按可用屏高截断行数；控制器传入它所在屏幕的容量，保证窗口与内容一致。
    /// 视频算力区优先占位，所以容量要按平台行数先扣掉那一块。
    var railRowCapacity: (_ videoRows: Int) -> Int = { videoRows in
        EnergyPanelLayout.railRowCapacity(screenHeight: NSScreen.main?.visibleFrame.height ?? 0,
                                          videoRows: videoRows)
    }
    @AppStorage("energy-panel-compact-size-level") private var sizeLevel = "level1"
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let isRail = store.mode == .compact && store.panelForm == .rail
        let compactBase = isRail
            ? EnergyPanelLayout.railSize(rows: railRows, videoRows: railVideoRows)
            : EnergyPanelLayout.compactBaseSize(
                accounts: store.compactBalanceReadings.count,
                showsCountdown: store.showsResetCountdown,
                showsPricing: store.showsPricingRow,
                showsFocus: store.showsFocusRow
            )
        let base = store.mode == .compact ? compactBase : EnergyPanelLayout.expandedSize
        let scale = isRail ? 1 : (CompactPanelSize(rawValue: sizeLevel)?.scale ?? 1)
        ZStack(alignment: .topLeading) {
            if isRail {
                SideRailView(
                    readings: store.compactBalanceReadings,
                    advice: store.compactAdvice,
                    rows: railRows,
                    showAccount: { store.activate(.account($0)) },
                    radarSnapshot: store.radarSnapshot,
                    showsCountdown: store.showsResetCountdown,
                    showRadar: { store.setMode(.radar) },
                    pricingSnapshot: store.pricingSnapshot,
                    showsPricing: store.showsPricingRow,
                    showPricing: { store.setMode(.pricing) },
                    focusState: store.focusState,
                    focusSettings: store.focusSettings,
                    showsFocus: store.showsFocusRow,
                    toggleFocus: { store.toggleFocus() },
                    videoPlatforms: store.railVideoReadings,
                    videoRows: railVideoRows,
                    showVideo: { store.activate(.page(.balance)) })
                    .frame(width: compactBase.width, height: compactBase.height)
                    .transition(.opacity)
            } else if store.mode == .compact {
                CompactEnergyBar(readings: store.compactBalanceReadings, advice: store.compactAdvice,
                    todayTokens: store.hasLoadedProjects ? store.projectSummary.allProjectTotals.totalTokens : nil,
                    projectError: store.projectRefreshError,
                    showAccount: { store.activate(.account($0)) },
                    showAccounts: { store.setMode(.balance) },
                    showProjects: { store.setMode(.projects) },
                    radarSnapshot: store.radarSnapshot, radarLoading: store.isRefreshingRadar,
                    showsCountdown: store.showsResetCountdown,
                    showRadar: { store.setMode(.radar) },
                    pricingSnapshot: store.pricingSnapshot,
                    showsPricing: store.showsPricingRow,
                    showPricing: { store.setMode(.pricing) },
                    nightWatchMode: store.nightWatchMode,
                    nightWatchActive: store.isNightWatchActive,
                    nightWatchConfirming: store.isNightWatchConfirming,
                    nightWatchConfirmRemaining: store.nightWatchConfirmRemaining,
                    nightWatchElapsed: store.nightWatchElapsedText,
                    nightWatchNotice: store.nightWatchNoticeText,
                    toggleNightWatch: { store.requestNightWatchToggle() },
                    focusState: store.focusState,
                    focusSettings: store.focusSettings,
                    showsFocus: store.showsFocusRow,
                    toggleFocus: { store.toggleFocus() })
                    .frame(width: compactBase.width, height: compactBase.height)
                    .transition(.opacity)
            } else {
                EnergyDashboardView(store: store, refresh: refresh,
                    showMore: showMore, collapse: { store.setCompactMode() })
                    .frame(width: EnergyPanelLayout.expandedSize.width, height: EnergyPanelLayout.expandedSize.height)
                    .transition(.opacity)
            }
        // Match the panel resize curve so the content and window settle together.
        }.animation(reduceMotion ? nil : .timingCurve(0.22, 0.8, 0.2, 1, duration: 0.28), value: store.mode == .compact)
            .frame(width: base.width, height: base.height)
            .scaleEffect(scale, anchor: .topLeading)
            .frame(width: base.width * scale, height: base.height * scale, alignment: .topLeading)
            .energyPanelSurface(
                cornerRadius: (store.mode == .compact
                    ? EnergyVisualStyle.compactCornerRadius : EnergyVisualStyle.panelCornerRadius) * scale,
                style: store.mode == .compact ? .glance : .panel)
    }

    /// 视频区的行数与控制器算窗口高度时用的是同一个来源（`store.railVideoReadings`）。
    private var railVideoRows: Int { store.railVideoRows }

    private var railRows: Int {
        EnergyPanelLayout.railRows(
            visibleAccounts: store.compactBalanceReadings.count,
            capacity: railRowCapacity(railVideoRows))
    }
}
