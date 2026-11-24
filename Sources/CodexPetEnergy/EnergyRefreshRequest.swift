import Foundation

struct EnergyRefreshRequest: Equatable {
    var codex = false
    var projects = false
    var radar = false
    var leaderboard = false
    var news = false
    /// 系统页的「刷新」只重读本机计数：不联网、不顺带刷视频算力。
    var system = false
    var balances: Set<BalanceProvider> = []

    /// 整个请求只有系统页一项，用来跳过顶层的视频算力顺带刷新。
    var isSystemOnly: Bool {
        system && !codex && !projects && !radar && !leaderboard && !news && balances.isEmpty
    }

    static func forPage(_ mode: EnergyPanelMode, accountID: String) -> Self {
        switch mode {
        case .quota:
            if accountID == BalanceReading.codexID { return Self(codex: true) }
            return Self(balances: BalanceProvider(rawValue: accountID).map { [$0] } ?? [])
        case .balance, .compact: return Self(codex: true, balances: Set(BalanceProvider.allCases))
        case .projects: return Self(projects: true, balances: Set(BalanceProvider.allCases))
        /// 趋势页读本机归档与时序，不触发任何网络刷新。
        case .trends: return Self()
        /// 系统页同理：读数全来自本机内核计数。
        case .system: return Self(system: true)
        case .radar: return Self(radar: true)
        case .pricing: return Self()
        case .leaderboard: return Self(leaderboard: true)
        case .news: return Self(news: true)
        }
    }
}
