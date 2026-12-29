import AppKit
import SwiftUI

struct EnergyPanelView: View {
    @ObservedObject var store: EnergyStore
    let refresh: () -> Void
    let showMore: () -> Void
    var railScreenHeight: () -> CGFloat = { NSScreen.main?.visibleFrame.height ?? 0 }
    var railSizeDidChange: () -> Void = {}
    @AppStorage("energy-panel-compact-size-level") private var sizeLevel = "level1"
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let isRail = store.mode == .compact && store.panelForm == .rail
        let rail = isRail ? store.railLayout(screenHeight: railScreenHeight()) : nil
        let compactBase = rail?.size ?? EnergyPanelLayout.compactBaseSize(
                accounts: store.compactBalanceReadings.count,
                showsCountdown: store.showsResetCountdown,
                showsPricing: store.showsPricingRow,
                showsFocus: store.showsFocusRow
            )
        let base = store.mode == .compact ? compactBase : EnergyPanelLayout.expandedSize
        let scale = isRail ? 1 : (CompactPanelSize(rawValue: sizeLevel)?.scale ?? 1)
        ZStack(alignment: .topLeading) {
            if let rail {
                ZStack(alignment: .top) {
                    if rail.isGlance {
                        RailGlanceView(finalCountdown: store.finalRadarCountdown, readings: rail.readings, videos: store.railVideoReadings,
                            focus: store.focusState, settings: store.focusSettings,
                            standby: store.isNightWatchActive ? store.nightWatchMode : nil,
                            sleepDeadline: store.sleepDeadline, sleepProblem: store.sleepProblem,
                            expand: { store.setRailCondensed(false) },
                            radarSnapshot: store.radarSnapshot,
                            showRadar: { store.setMode(.radar) },
                            showAG: { store.activate(.antigravityRadar) })
                    } else {
                        SideRailView(
                            readings: rail.readings,
                            advice: store.compactAdvice,
                            codexResetRows: rail.codexResetRows,
                            resetCreditViewportRows: rail.resetCreditViewportRows,
                            showsAPIBenefit: rail.showsAPIBenefit,
                            accountResetRows: rail.accountResetRows,
                            resetCredits: store.resetCredits,
                            now: store.clockNow,
                            showAccount: { store.activate(.account($0)) },
                            radarSnapshot: store.radarSnapshot,
                            radarForecastRows: rail.radarForecastRows,
                            showsCountdown: store.showsResetCountdown,
                            showRadar: { store.setMode(.radar) },
                            showAG: { store.activate(.antigravityRadar) },
                            pricingSnapshot: store.pricingSnapshot,
                            showsPricing: store.showsPricingRow,
                            showPricing: { store.setMode(.pricing) },
                            focusState: store.focusState,
                            focusSettings: store.focusSettings,
                            showsFocus: store.showsFocusRow,
                            toggleFocus: { store.toggleFocus() },
                            videoPlatforms: store.railVideoReadings,
                            videoRows: store.railVideoRows,
                            showVideo: { store.activate(.page(.balance)) },
                            nightWatch: rail.showsNightWatch ? RailNightWatchRow(
                                mode: store.nightWatchMode, isActive: store.isNightWatchActive,
                                confirmRemaining: store.nightWatchConfirmRemaining,
                                status: store.nightWatchNoticeText ?? store.nightWatchElapsedText,
                                sleepDeadline: store.sleepDeadline, sleepProblem: store.sleepProblem,
                                chooseMode: { store.activate(.nightWatchMode) },
                                toggle: { store.activate(.nightWatch) }) : nil)
                    }
                }
                    .frame(width: compactBase.width, height: compactBase.height)
                    .onChange(of: rail.size) { _ in railSizeDidChange() }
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
                    nightWatchNotice: store.sleepStatus ?? store.nightWatchNoticeText,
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

}
