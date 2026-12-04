import SwiftUI

struct EnergyDashboardView: View {
    @ObservedObject var store: EnergyStore
    let refresh: () -> Void
    let showMore: () -> Void
    let collapse: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var orderedAccounts: [BalanceReading] {
        let readings = store.allBalanceReadings
        return readings.filter { $0.id != BalanceProvider.doubao.id }
            + readings.filter { $0.id == BalanceProvider.doubao.id }
    }

    var body: some View {
        VStack(spacing: 0) {
            DashboardHeader(
                lastUpdated: lastUpdated,
                isRefreshing: store.currentPageIsRefreshing,
                refreshError: refreshError,
                sourceTitle: sourceTitle,
                refresh: refresh,
                showMore: showMore,
                collapse: collapse
            )

            DashboardTabPicker(
                selection: store.mode,
                select: { store.selectDashboardTab($0) }
            )
            .padding(.horizontal, EnergyVisualStyle.panelInset)
            .padding(.bottom, 18)

            ZStack {
                if store.mode == .balance {
                    AccountOverviewPanel(
                        readings: orderedAccounts,
                        advice: store.balanceAdvice,
                        todayUsage: store.todayUsage,
                        lastUpdated: store.lastBalanceUpdate,
                        refreshError: store.balanceRefreshError,
                        isLoading: store.isRefreshingBalances,
                        videoCompute: store.videoCompute,
                        refreshingVideoPlatforms: store.refreshingVideoPlatforms,
                        retryVideoPlatform: store.retryVideoPlatform,
                        openVideoBudget: { VideoBudgetWindow.shared.show(store: store) },
                        select: { id in
                            store.selectAccount(id)
                            store.setMode(.quota)
                        }
                    )
                    .transition(pageTransition)
                } else if store.mode == .quota {
                    AccountDetailPanel(
                        readings: orderedAccounts,
                        advice: store.balanceAdvice,
                        todayUsage: store.todayUsage,
                        quotaLimits: store.quotaLimits,
                        resetCredits: store.resetCredits,
                        selectedAccountID: store.selectedAccountID,
                        select: { store.selectAccount($0) },
                        quotaLastUpdated: store.lastQuotaUpdate,
                        quotaRefreshError: store.quotaRefreshError,
                        balanceLastUpdated: store.lastBalanceUpdate,
                        balanceRefreshError: store.balanceRefreshError,
                        quotaIsRefreshing: store.isRefreshing,
                        balanceIsRefreshing: store.isRefreshingBalances
                    )
                    .transition(pageTransition)
                } else if store.mode == .pricing {
                    PricingDetailPanel(
                        snapshot: store.pricingSnapshot,
                        leaderboard: store.leaderboardSnapshot,
                        now: store.clockNow
                    )
                    .transition(pageTransition)
                } else if store.mode == .trends {
                    TrendsDetailPanel(snapshot: store.insights, now: store.clockNow,
                                      export: { format in store.exportInsights(format) })
                    .transition(pageTransition)
                } else if store.mode == .system {
                    SystemDetailPanel(snapshot: store.systemSnapshot,
                                      isLoading: store.isSystemSampling && store.systemSnapshot == nil,
                                      error: store.systemError)
                        .transition(pageTransition)
                } else if EnergyPanelMode.intelModes.contains(store.mode) {
                    IntelDetailView(store: store, refresh: refresh)
                        .transition(pageTransition)
                } else {
                    EnergyDetailPanel(
                        summary: store.projectSummary,
                        isLoading: !store.hasLoadedProjects,
                        error: store.projectRefreshError,
                        codexTokens: store.hasLoadedProjects ? store.projectSummary.allProjectTotals.totalTokens : nil,
                        accountReadings: store.allBalanceReadings,
                        todayUsage: store.todayUsage
                    )
                    .transition(pageTransition)
                }
            }
            .animation(pageAnimation, value: store.mode)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var lastUpdated: Date? { store.currentPageLastUpdated }
    private var refreshError: String? { store.currentPageError }

    private var sourceTitle: String {
        switch store.mode {
        case .radar: "公开重置信号"
        case .leaderboard: "OpenRouter"
        case .news: "公开资讯源"
        case .projects: "本地日志"
        case .trends: "本机归档"
        case .system: "本机实时"
        case .balance: "本机账户"
        case .pricing: "模型价格"
        default: "账户额度"
        }
    }

    private var pageAnimation: Animation {
        reduceMotion ? .linear(duration: 0.1) : EnergyVisualStyle.contentAnimation
    }

    private var pageTransition: AnyTransition {
        reduceMotion
            ? .opacity
            : .opacity.combined(with: .offset(y: 3))
    }
}
