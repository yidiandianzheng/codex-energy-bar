import SwiftUI

/// 资讯页：OpenAI、Hugging Face、TechCrunch 等公开 RSS 头条，按日期分组。
/// 单源失败只提示来源，不清空整页；无日期条目归入「更早」。
struct NewsDetailView: View {
    let snapshot: NewsSnapshot?
    let loading: Bool
    let error: String?
    let now: Date
    let refresh: () -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                header
                if let snapshot, !snapshot.items.isEmpty {
                    ForEach(sections(snapshot), id: \.title) { section in
                        sectionView(section)
                    }
                    footer(snapshot)
                } else if loading {
                    loadingState
                } else {
                    emptyState
                }
            }
            .padding(.horizontal, EnergyVisualStyle.panelInset)
            .padding(.bottom, 18)
        }
    }

    // MARK: 页头

    private var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Text("资讯").font(EnergyTypography.Detail.title)
                Spacer(minLength: 0)
                if loading {
                    ProgressView().scaleEffect(0.6).frame(width: 16, height: 16)
                } else {
                    Button(action: refresh) {
                        Image(systemName: "arrow.clockwise")
                            .font(EnergyTypography.Detail.caption)
                            .foregroundStyle(.secondary)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("刷新资讯")
                }
            }
            Text("AI 大厂与科技媒体的最新头条，每 30 分钟自动更新。")
                .font(EnergyTypography.Detail.caption)
                .foregroundStyle(.secondary)
            if let error {
                Label(error, systemImage: "exclamationmark.triangle")
                    .font(EnergyTypography.Detail.caption)
                    .foregroundStyle(EnergyVisualStyle.warningAccent)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let snapshot {
                Text("更新于 \(Self.dateText(snapshot.checkedAt)) · \(availableSourceText(snapshot))")
                    .font(EnergyTypography.Detail.caption)
                    .foregroundStyle(.secondary)
                if !snapshot.failures.isEmpty {
                    Text("暂缺：\(snapshot.failures.joined(separator: "、"))")
                        .font(EnergyTypography.Detail.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private func availableSourceText(_ snapshot: NewsSnapshot) -> String {
        "\(NewsSource.allCases.count - snapshot.failures.count)/\(NewsSource.allCases.count) 个来源"
    }

    // MARK: 分组

    private struct DaySection {
        let title: String
        let items: [NewsItem]
    }

    private func sections(_ snapshot: NewsSnapshot) -> [DaySection] {
        let calendar = Calendar.current
        let yesterday = calendar.date(byAdding: .day, value: -1, to: now)
        var today: [NewsItem] = []
        var recent: [NewsItem] = []
        var earlier: [NewsItem] = []
        for item in snapshot.items {
            if let date = item.publishedAt, calendar.isDate(date, inSameDayAs: now) {
                today.append(item)
            } else if let date = item.publishedAt, let yesterday, calendar.isDate(date, inSameDayAs: yesterday) {
                recent.append(item)
            } else {
                earlier.append(item)
            }
        }
        var result: [DaySection] = []
        if !today.isEmpty { result.append(DaySection(title: "今天", items: today)) }
        if !recent.isEmpty { result.append(DaySection(title: "昨天", items: recent)) }
        if !earlier.isEmpty { result.append(DaySection(title: "更早", items: earlier)) }
        return result
    }

    private func sectionView(_ section: DaySection) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(section.title)
                .font(EnergyTypography.Detail.caption)
                .foregroundStyle(.secondary)
                .padding(.leading, 2)
            VStack(spacing: 0) {
                ForEach(Array(section.items.enumerated()), id: \.element.id) { index, item in
                    NewsRow(item: item, now: now)
                    if index < section.items.count - 1 {
                        Rectangle().fill(EnergyVisualStyle.hairline)
                            .frame(height: 0.5)
                            .padding(.horizontal, 10)
                    }
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: EnergyVisualStyle.cardCornerRadius))
            .energyCardSurface()
        }
    }

    // MARK: 状态与脚注

    private var loadingState: some View {
        VStack(spacing: 8) {
            ProgressView()
            Text("正在拉取资讯…")
                .font(EnergyTypography.Detail.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 40)
    }

    private var emptyState: some View {
        VStack(spacing: 8) {
            Image(systemName: "newspaper")
                .font(EnergyTypography.Icon.section)
                .foregroundStyle(.secondary)
            Text("暂无资讯")
                .font(EnergyTypography.Detail.chip)
            Button("重试", action: refresh)
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .tint(EnergyVisualStyle.computeAccent)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 40)
    }

    private func footer(_ snapshot: NewsSnapshot) -> some View {
        Text("来源：\(NewsSource.allCases.map(\.title).joined(separator: " / "))。只读取公开 RSS，不登录、不上传本地数据；点击标题在浏览器打开原文。")
            .font(EnergyTypography.Detail.caption)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    private static func dateText(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "MM-dd HH:mm"
        formatter.timeZone = .current
        return formatter.string(from: date)
    }
}

private struct NewsRow: View {
    let item: NewsItem
    let now: Date
    @State private var hovered = false
    @Environment(\.openURL) private var openURL

    var body: some View {
        Button { openURL(item.url) } label: {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 5) {
                    Text(item.source.title)
                        .font(EnergyTypography.Detail.chip)
                        .foregroundStyle(.primary)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(Capsule().fill(EnergyVisualStyle.subtleFill))
                        .overlay(Capsule().stroke(EnergyVisualStyle.hairline, lineWidth: 0.5))
                    Text(item.timeText(now: now))
                        .font(EnergyTypography.Detail.meta)
                        .foregroundStyle(.secondary)
                    Spacer(minLength: 0)
                    Image(systemName: "arrow.up.right")
                        .font(EnergyTypography.Icon.compact)
                        .foregroundStyle(.tertiary)
                }
                Text(item.title)
                    .font(EnergyTypography.Detail.label)
                    .foregroundStyle(.primary)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                if let summary = item.summary {
                    Text(summary)
                        .font(EnergyTypography.Detail.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            .background(hovered ? EnergyVisualStyle.hoverFill : .clear)
        }
        .buttonStyle(.plain)
        .onHover { hovered = $0 }
        .accessibilityLabel("\(item.source.title)，\(item.title)")
    }
}
