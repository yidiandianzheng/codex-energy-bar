import SwiftUI

/// 「情报」一级页：雷达 / 榜单 / 资讯三个子页共用一条胶囊切换条。
/// 子页保留各自的页头与刷新按钮，方便单独重试。
struct IntelDetailView: View {
    @ObservedObject var store: EnergyStore
    let refresh: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            chipBar
                .padding(.horizontal, EnergyVisualStyle.panelInset)
                .padding(.bottom, 8)
            content
        }
    }

    private var chipBar: some View {
        HStack(spacing: 6) {
            ForEach(EnergyPanelMode.intelModes, id: \.self) { mode in
                chip(mode)
            }
            Spacer(minLength: 0)
        }
    }

    private func chip(_ mode: EnergyPanelMode) -> some View {
        let selected = store.mode == mode
        return Button { store.setMode(mode) } label: {
            HStack(spacing: 4) {
                Image(systemName: mode.systemImage)
                    .font(EnergyTypography.Icon.compact)
                Text(mode.title)
                    .font(EnergyTypography.Detail.caption)
            }
            .foregroundStyle(selected ? Color.primary : Color.secondary)
            .padding(.horizontal, 9)
            .padding(.vertical, 3)
            .background(Capsule().fill(selected ? EnergyVisualStyle.elevatedFill : .clear))
            .overlay(Capsule().stroke(selected ? EnergyVisualStyle.statusChipStroke : .clear, lineWidth: 0.5))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    @ViewBuilder private var content: some View {
        switch store.mode {
        case .leaderboard:
            ModelLeaderboardDetailView(
                snapshot: store.leaderboardSnapshot,
                loading: store.isRefreshingLeaderboard,
                error: store.leaderboardError,
                refresh: refresh
            )
        case .news:
            NewsDetailView(
                snapshot: store.newsSnapshot,
                loading: store.isRefreshingNews,
                error: store.newsError,
                now: store.clockNow,
                refresh: refresh
            )
        default:
            ResetRadarDetailView(snapshot: store.radarSnapshot, loading: store.isRefreshingRadar,
                account: store.allBalanceReadings.first { $0.id == BalanceProvider.antigravity.id },
                showAG: $store.showsAntigravityRadar,
                queuedUntil: store.radarRefreshQueuedUntil, refresh: store.requestRadarRefresh)
        }
    }
}
