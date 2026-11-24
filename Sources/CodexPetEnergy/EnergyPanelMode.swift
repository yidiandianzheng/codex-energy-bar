enum EnergyPanelMode: String, Hashable {
    case compact
    case projects
    case trends
    case system
    case quota
    case balance
    case radar
    case pricing
    case leaderboard
    case news

    /// 「情报」页里的三个子页：重置雷达、模型榜、资讯。
    static let intelModes: [EnergyPanelMode] = [.radar, .leaderboard, .news]

    var title: String {
        switch self {
        case .compact: "算力环"
        case .projects: "今日用量"
        case .trends: "使用趋势"
        case .system: "系统"
        case .quota: "账户"
        case .balance: "总览"
        case .radar: "重置雷达"
        case .pricing: "省钱灯"
        case .leaderboard: "模型榜"
        case .news: "资讯"
        }
    }

    var systemImage: String {
        switch self {
        case .compact: "gauge.with.dots.needle.50percent"
        case .projects: "chart.bar.xaxis"
        case .trends: "chart.bar"
        case .system: "cpu"
        case .quota: "person.crop.circle"
        case .balance: "square.grid.2x2"
        case .radar: "dot.radiowaves.left.and.right"
        case .pricing: "yensign.circle"
        case .leaderboard: "chart.line.uptrend.xyaxis"
        case .news: "newspaper"
        }
    }
}

/// 详情页顶部的一级页签。雷达、榜单和资讯同属「情报」，避免页签过密。
enum DashboardTab: String, CaseIterable, Identifiable {
    case balance
    case quota
    case projects
    case trends
    case system
    case pricing
    case intel

    var id: String { rawValue }

    var title: String {
        switch self {
        case .balance: "总览"
        case .quota: "账户"
        case .projects: "用量"
        case .trends: "趋势"
        case .system: "系统"
        case .pricing: "省钱灯"
        case .intel: "情报"
        }
    }

    var systemImage: String {
        switch self {
        case .balance: "square.grid.2x2"
        case .quota: "person.crop.circle"
        case .projects: "chart.bar.xaxis"
        case .trends: "chart.bar"
        case .system: "cpu"
        case .pricing: "yensign.circle"
        case .intel: "binoculars"
        }
    }

    var defaultMode: EnergyPanelMode {
        switch self {
        case .balance: .balance
        case .quota: .quota
        case .projects: .projects
        case .trends: .trends
        case .system: .system
        case .pricing: .pricing
        case .intel: .radar
        }
    }

    static func tab(for mode: EnergyPanelMode) -> DashboardTab {
        switch mode {
        case .balance: .balance
        case .quota: .quota
        case .projects: .projects
        case .trends: .trends
        case .system: .system
        case .pricing: .pricing
        case .radar, .leaderboard, .news: .intel
        case .compact: .balance
        }
    }
}
