import SwiftUI

/// 使用趋势页：本机每日归档 + 额度耗尽预测 + 跨账户调度建议 + 导出。
/// 对标 token-monitor 的 Usage Dashboard 与 quotabar 的 forecast / headroom，
/// 但只展示本机已经真实积累的数据；没有样本时明确写「未知」，不画假曲线。
struct TrendsDetailPanel: View {
    let snapshot: UsageInsightsSnapshot
    let now: Date
    /// 返回导出文件路径；nil 表示写盘失败（例如自检环境）。
    let export: (String) -> String?

    @State private var exportedPath: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                header
                summary
                chartSection
                forecastSection
                headroomSection
                alertSection
                exportSection
                footnote
            }
            .padding(.horizontal, EnergyVisualStyle.panelInset)
            .padding(.bottom, 18)
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("使用趋势").font(EnergyTypography.Detail.title)
            Text("每日 Token 在本机归档；耗尽预测按最近一小时的实际消耗速度外推。")
                .font(EnergyTypography.Detail.caption)
                .foregroundStyle(.secondary)
        }
    }

    private var summary: some View {
        HStack(alignment: .top, spacing: 12) {
            metric("今日 Token", formatted(snapshot.todayTokens))
            metric("归档天数", "\(snapshot.dayCount) 天")
            metric("重置前耗尽", "\(snapshot.beforeResetCount) 个窗口")
        }
        .padding(EnergyVisualStyle.cardInset)
        .background(EnergyVisualStyle.cardFill, in: RoundedRectangle(cornerRadius: EnergyVisualStyle.cardCornerRadius, style: .continuous))
    }

    private func metric(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).font(EnergyTypography.Detail.caption).foregroundStyle(.secondary)
            Text(value).font(EnergyTypography.Detail.rowValue).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var days: [UsageHistoryDay] { snapshot.recentDays }
    private var maxTokens: Int { max(1, days.map(\.totalTokens).max() ?? 1) }

    private var chartSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionTitle("近 30 日用量", symbol: "chart.bar")
            if days.isEmpty {
                emptyText("历史从现在开始记录。明天再打开这一页，就能看到今天与昨天的对比。")
            } else {
                HStack(alignment: .bottom, spacing: 3) {
                    ForEach(days, id: \.date) { day in
                        VStack(spacing: 2) {
                            Spacer(minLength: 0)
                            RoundedRectangle(cornerRadius: 2, style: .continuous)
                                .fill(EnergyVisualStyle.computeAccent.opacity(day.totalTokens > 0 ? 0.72 : 0.12))
                                .frame(height: max(2, CGFloat(day.totalTokens) / CGFloat(maxTokens) * 72))
                        }
                        .frame(maxWidth: .infinity, minHeight: 74)
                        .accessibilityLabel("\(day.date) \(formatted(day.totalTokens)) token")
                    }
                }
                HStack {
                    Text(days.first?.date ?? "").font(EnergyTypography.Detail.caption).foregroundStyle(.secondary)
                    Spacer(minLength: 0)
                    Text("峰值 \(formatted(maxTokens))").font(EnergyTypography.Detail.caption).foregroundStyle(.secondary)
                    Spacer(minLength: 0)
                    Text(days.last?.date ?? "").font(EnergyTypography.Detail.caption).foregroundStyle(.secondary)
                }
            }
        }
        .padding(EnergyVisualStyle.cardInset)
        .background(EnergyVisualStyle.cardFill, in: RoundedRectangle(cornerRadius: EnergyVisualStyle.cardCornerRadius, style: .continuous))
    }

    private struct ForecastRow: Identifiable {
        let id: String
        let forecast: QuotaExhaustionForecast
    }

    private var forecasts: [ForecastRow] {
        snapshot.forecasts
            .sorted { lhs, rhs in
                let left = lhs.value.isBeforeReset ? 0 : 1
                let right = rhs.value.isBeforeReset ? 0 : 1
                return left == right ? lhs.key < rhs.key : left < right
            }
            .prefix(6)
            .map { ForecastRow(id: $0.key, forecast: $0.value) }
    }

    private var forecastSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionTitle("额度耗尽预测", symbol: "clock")
            if forecasts.isEmpty {
                emptyText("还没有足够的连续读数。需要同一窗口 4 个以上样本、跨度至少 15 分钟，且读数在 10 分钟内。")
            } else {
                ForEach(forecasts) { row in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(snapshot.title(for: row.id))
                            .font(EnergyTypography.Detail.label).lineLimit(1)
                        Text(forecastText(row.forecast))
                            .font(EnergyTypography.Detail.caption)
                            .foregroundStyle(row.forecast.isBeforeReset ? EnergyVisualStyle.warningAccent : .secondary)
                            .fixedSize(horizontal: false, vertical: true)
                        if let pace = snapshot.pace[row.id] {
                            Text(pace.label == "unknown"
                                 ? "节奏：\(pace.title)（\(pace.windowLengthText)）"
                                 : "节奏：\(pace.title)（按\(pace.windowLengthText)算，已用与已过时间相差 \(Int(pace.delta.rounded())) 点）")
                                .font(EnergyTypography.Detail.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(.vertical, 4)
                    if row.id != forecasts.last?.id {
                        Divider().background(EnergyVisualStyle.hairline)
                    }
                }
            }
        }
        .padding(EnergyVisualStyle.cardInset)
        .background(EnergyVisualStyle.cardFill, in: RoundedRectangle(cornerRadius: EnergyVisualStyle.cardCornerRadius, style: .continuous))
    }

    @ViewBuilder
    private var headroomSection: some View {
        if let headroom = snapshot.headroom {
            VStack(alignment: .leading, spacing: 6) {
                sectionTitle("跨账户调度建议", symbol: "arrow.triangle.swap")
                Text("\(snapshot.accountTitle(for: headroom.constrainedProvider))的\(windowLabel(headroom.constrainedWindowKey))剩 \(Int(headroom.constrainedRemaining.rounded()))%，"
                     + "建议先用\(snapshot.accountTitle(for: headroom.alternativeProvider))（\(windowLabel(headroom.alternativeWindowKey))还有 \(Int(headroom.alternativeRemaining.rounded()))%）。")
                    .font(EnergyTypography.Detail.body)
                    .fixedSize(horizontal: false, vertical: true)
                Text("触发条件：周 / 月这类长窗口已用 ≥80% 或预测在重置前耗尽；备选账户的长窗口需剩余 ≥40% 且至少多 30 个百分点。余额与积分账户不参与横向比较。")
                    .font(EnergyTypography.Detail.caption).foregroundStyle(.secondary)
            }
            .padding(EnergyVisualStyle.cardInset)
            .background(EnergyVisualStyle.cardFill, in: RoundedRectangle(cornerRadius: EnergyVisualStyle.cardCornerRadius, style: .continuous))
        } else if let wait = snapshot.windowWaitHint {
            VStack(alignment: .leading, spacing: 6) {
                sectionTitle("等本窗口重置", symbol: "clock.arrow.circlepath")
                Text("\(snapshot.accountTitle(for: wait.provider))的\(wait.windowTitle)剩 \(Int(wait.remainingPercent.rounded()))%，"
                     + "\(resetPhrase(wait.resetAt))，不必换账户。")
                    .font(EnergyTypography.Detail.body)
                    .fixedSize(horizontal: false, vertical: true)
                Text("只有 5 小时这类短窗口越线时不做跨账户调度：重置后同一个账户就能继续用。")
                    .font(EnergyTypography.Detail.caption).foregroundStyle(.secondary)
            }
            .padding(EnergyVisualStyle.cardInset)
            .background(EnergyVisualStyle.cardFill, in: RoundedRectangle(cornerRadius: EnergyVisualStyle.cardCornerRadius, style: .continuous))
        }
    }

    /// 建议里只报窗口时长，完整的「账户 · 窗口」标题在面板上太长。
    private func windowLabel(_ windowKey: String) -> String {
        guard let title = snapshot.windowTitles[windowKey] else { return "本窗口" }
        let prefix = "\(snapshot.accountTitle(for: windowKey.split(separator: ":").first.map(String.init) ?? "")) · "
        return title.hasPrefix(prefix) ? String(title.dropFirst(prefix.count)) : title
    }

    private func resetPhrase(_ resetAt: Date?) -> String {
        guard let resetAt else { return "重置时间未知" }
        let interval = resetAt.timeIntervalSince(Date())
        guard interval > 0 else { return "已进入重置" }
        if interval < 3_600 { return "约 \(max(1, Int(interval / 60))) 分钟后重置" }
        if interval < 86_400 { return "约 \(Int(interval / 3_600)) 小时后重置" }
        return "约 \(Int(interval / 86_400)) 天后重置"
    }

    @ViewBuilder
    private var alertSection: some View {
        if !snapshot.alerts.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                sectionTitle("本次阈值告警", symbol: "bell")
                ForEach(snapshot.alerts, id: \.windowKey) { event in
                    Text("\(snapshot.title(for: event.windowKey))：已用 \(Int(event.usedPercent))% · \(alertTitle(event))")
                        .font(EnergyTypography.Detail.caption)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Text("同一窗口同一档告警 12 小时内只报一次；失败或过期读数不触发告警。")
                    .font(EnergyTypography.Detail.caption).foregroundStyle(.secondary)
            }
            .padding(EnergyVisualStyle.cardInset)
            .background(EnergyVisualStyle.cardFill, in: RoundedRectangle(cornerRadius: EnergyVisualStyle.cardCornerRadius, style: .continuous))
        }
    }

    private var exportSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionTitle("导出", symbol: "square.and.arrow.up")
            HStack(spacing: 8) {
                Button("导出 JSON") { exportedPath = export("json") }
                    .font(EnergyTypography.Detail.chip)
                Button("导出 CSV") { exportedPath = export("csv") }
                    .font(EnergyTypography.Detail.chip)
            }
            .buttonStyle(.bordered)
            if let exportedPath {
                Text(exportedPath)
                    .font(EnergyTypography.Detail.meta)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .textSelection(.enabled)
            }
            Text("也可在终端执行 energyctl export json|csv。导出只含聚合用量，不含凭据、会话正文或项目路径。")
                .font(EnergyTypography.Detail.caption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(EnergyVisualStyle.cardInset)
        .background(EnergyVisualStyle.cardFill, in: RoundedRectangle(cornerRadius: EnergyVisualStyle.cardCornerRadius, style: .continuous))
    }

    private var footnote: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("成本估算暂未启用：本机会话日志没有模型归属，且现有价格表按人民币计价，"
                 + "无法与归档口径可靠对齐。未定价数据一律留空，不显示 ¥0.00。")
                .font(EnergyTypography.Detail.caption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Text("归档保留 730 天，按上海自然日切分；读数序列与每日归档都只保存在本机。")
                .font(EnergyTypography.Detail.caption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func sectionTitle(_ text: String, symbol: String) -> some View {
        HStack(spacing: 5) {
            Image(systemName: symbol).font(EnergyTypography.Icon.standard).foregroundStyle(.secondary)
                .accessibilityHidden(true)
            Text(text).font(EnergyTypography.Detail.section)
        }
    }

    private func emptyText(_ text: String) -> some View {
        Text(text).font(EnergyTypography.Detail.caption).foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.vertical, 8)
    }

    private func alertTitle(_ event: QuotaAlertEvent) -> String {
        switch event.level {
        case 3: return "额度耗尽"
        case 2: return "剩 5%，严重"
        default: return "剩 20%，提醒"
        }
    }

    private func forecastText(_ forecast: QuotaExhaustionForecast) -> String {
        switch forecast {
        case .unknown(let reason):
            return "暂不预测：\(reason.title)"
        case .beforeReset(let exhaustAt, let resetAt, let rate):
            return "按 \(String(format: "%.2f", rate)) 点/分钟，约 \(clock(exhaustAt)) 耗尽，早于 \(clock(resetAt)) 重置"
        case .afterReset(let resetAt, let rate):
            return "按 \(String(format: "%.2f", rate)) 点/分钟，可用到 \(clock(resetAt)) 重置"
        }
    }

    private func clock(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.timeZone = TimeZone(identifier: "Asia/Shanghai") ?? .current
        formatter.dateFormat = "HH:mm"
        return formatter.string(from: date)
    }

    private func formatted(_ value: Int) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.groupingSeparator = ","
        return formatter.string(from: NSNumber(value: value)) ?? "\(value)"
    }
}
