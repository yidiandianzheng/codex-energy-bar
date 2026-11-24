import SwiftUI

/// 「系统」页：本机 CPU / 内存 / 磁盘 / 网络 / 热压 / 进程能耗的只读实时视图。
///
/// 口径红线（与 docs/隐私与数据.md 一致）：
/// - 热状态是 macOS 给出的**热压等级**，不是摄氏度，界面上不出现温度符号；
/// - 进程能耗是「可读进程合计」，读不到的进程不计入，也不补 0；
/// - 应用行按最外层 `.app` 归并，只显示名字、进程数与当前指标，不显示路径、PID、用户。
struct SystemDetailPanel: View {
    let snapshot: SystemMetricsSnapshot?
    let isLoading: Bool
    let error: String?

    @State private var sortKey: SystemProcessSortKey = .cpu

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                header
                if let snapshot {
                    metricGrid(snapshot)
                    processCard(snapshot)
                } else {
                    waitingCard
                }
                footnote
            }
            .padding(.horizontal, EnergyVisualStyle.panelInset)
            .padding(.bottom, 18)
        }
    }

    // MARK: 页头

    private var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("系统").font(EnergyTypography.Detail.title)
            Text("CPU、内存、磁盘、网络与进程能耗都在本机读取；只在本页可见时采样，每 2 秒一次。")
                .font(EnergyTypography.Detail.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if let error {
                HStack(spacing: 4) {
                    Image(systemName: "exclamationmark.triangle").font(EnergyTypography.Icon.compact)
                        .accessibilityHidden(true)
                    Text(error).font(EnergyTypography.Detail.caption)
                }
                .foregroundStyle(EnergyVisualStyle.warningAccent)
                .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    // MARK: 六张指标卡

    private func metricGrid(_ snapshot: SystemMetricsSnapshot) -> some View {
        let columns = [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)]
        return LazyVGrid(columns: columns, alignment: .leading, spacing: 10) {
            metricCard(title: "CPU", symbol: "cpu",
                       value: snapshot.cpu.usageText,
                       detail: snapshot.cpu.coreCountText,
                       caption: snapshot.cpu.load1Minute.map { "1 分钟负载 \(SystemMetricsFormat.load($0))" },
                       ratio: snapshot.cpu.usedPercent.map { $0 / 100 })
            metricCard(title: "内存", symbol: "memorychip",
                       value: snapshot.memory.usedText,
                       detail: "共 \(snapshot.memory.totalText)",
                       caption: snapshot.memory.usedRatio.map { "已用 \(Int(($0 * 100).rounded()))%" },
                       ratio: snapshot.memory.usedRatio)
            metricCard(title: "磁盘", symbol: "internaldrive",
                       value: snapshot.disk.usedText,
                       detail: "共 \(snapshot.disk.totalText)",
                       caption: snapshot.disk.usedRatio.map { "已用 \(Int(($0 * 100).rounded()))%" },
                       ratio: snapshot.disk.usedRatio)
            metricCard(title: "网络", symbol: "network",
                       value: snapshot.network.downText,
                       detail: "下行速率",
                       caption: "上行 \(snapshot.network.upText)",
                       ratio: nil)
            thermalCard(snapshot.thermal)
            energyCard(snapshot.processEnergy)
        }
        .accessibilityElement(children: .contain)
    }

    private func metricCard(title: String, symbol: String, value: String, detail: String,
                            caption: String?, ratio: Double?) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            cardTitle(title, symbol: symbol)
            Text(value).font(EnergyTypography.Detail.gridValue).monospacedDigit().lineLimit(1)
                .accessibilityLabel("\(title) \(value)")
            Text(detail).font(EnergyTypography.Detail.meta).foregroundStyle(.secondary).lineLimit(1)
            if let caption {
                Text(caption).font(EnergyTypography.Detail.meta).foregroundStyle(.tertiary).lineLimit(1)
            }
            if let ratio { grayBar(ratio: ratio, label: "\(title) 已用比例") }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(EnergyVisualStyle.spacingMedium)
        .energyCardSurface()
    }

    /// 热压卡：只报等级与低电量模式，不报温度。
    private func thermalCard(_ thermal: SystemThermalMetrics) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            cardTitle("热状态", symbol: "thermometer.medium")
            Text(thermal.levelText).font(EnergyTypography.Detail.gridValue).lineLimit(1)
                .accessibilityLabel(thermal.level.accessibilityText)
            Text(thermal.isLowPowerMode ? "低电量模式：开启" : "低电量模式：关闭")
                .font(EnergyTypography.Detail.meta).foregroundStyle(.secondary).lineLimit(1)
            Text("macOS 仅提供热压等级，不显示摄氏度")
                .font(EnergyTypography.Detail.meta).foregroundStyle(.tertiary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(EnergyVisualStyle.spacingMedium)
        .energyCardSurface()
    }

    private func energyCard(_ energy: SystemProcessEnergyMetrics) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            cardTitle("进程能耗", symbol: "bolt")
            Text(energy.totalText).font(EnergyTypography.Detail.gridValue).monospacedDigit().lineLimit(1)
                .accessibilityLabel("可读进程合计能耗 \(energy.totalText)")
            Text("可读进程合计 · \(energy.readableProcessCount) 个进程")
                .font(EnergyTypography.Detail.meta).foregroundStyle(.secondary).lineLimit(1)
            Text("读不到能量计数器的进程不计入")
                .font(EnergyTypography.Detail.meta).foregroundStyle(.tertiary).lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(EnergyVisualStyle.spacingMedium)
        .energyCardSurface()
    }

    private func cardTitle(_ title: String, symbol: String) -> some View {
        HStack(spacing: 4) {
            Image(systemName: symbol).font(EnergyTypography.Icon.compact).foregroundStyle(.secondary)
                .accessibilityHidden(true)
            Text(title).font(EnergyTypography.Detail.caption).foregroundStyle(.secondary)
        }
    }

    /// 灰阶进度条：单色填充 + 淡槽，不引入系统蓝色 ProgressView。
    private func grayBar(ratio: Double, label: String) -> some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(EnergyVisualStyle.strongHairline)
                Capsule().fill(EnergyVisualStyle.computeAccent.opacity(0.7))
                    .frame(width: max(2, min(1, max(0, ratio)) * proxy.size.width))
            }
        }
        .frame(height: 4)
        .accessibilityElement()
        .accessibilityLabel(label)
        .accessibilityValue("\(Int((ratio * 100).rounded()))%")
    }

    // MARK: 首次采样 / 暂停

    private var waitingCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            cardTitle(isLoading ? "采样中…" : "等待采样", symbol: "hourglass")
            Text(isLoading
                 ? "首轮只建立基线，半秒后出现速率；这期间不给估算值。"
                 : "本页只在这块面板可见时采样，显示后自动继续。")
                .font(EnergyTypography.Detail.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(EnergyVisualStyle.spacingMedium)
        .energyCardSurface()
    }

    // MARK: 进程能耗排行

    private func processCard(_ snapshot: SystemMetricsSnapshot) -> some View {
        let rows = visibleApplications(snapshot)
        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                cardTitle("占用最高的应用", symbol: "chart.bar.fill")
                Spacer(minLength: 0)
            }
            Picker("排序依据", selection: $sortKey) {
                ForEach(SystemProcessSortKey.allCases, id: \.self) { key in
                    Text(key.title).tag(key)
                }
            }
            .labelsHidden()
            .pickerStyle(.segmented)
            .frame(height: 22)

            if rows.isEmpty {
                Text("暂无可读进程。")
                    .font(EnergyTypography.Detail.caption)
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 6)
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(rows.enumerated()), id: \.element.id) { index, application in
                        processRow(application)
                        if index < rows.count - 1 {
                            Divider().background(EnergyVisualStyle.hairline)
                        }
                    }
                }
            }
            Text("按最外层 .app 归并：助手、插件与 XPC 进程合进宿主应用统计。")
                .font(EnergyTypography.Detail.meta)
                .foregroundStyle(.tertiary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(EnergyVisualStyle.spacingMedium)
        .energyCardSurface()
    }

    private func visibleApplications(_ snapshot: SystemMetricsSnapshot) -> [SystemApplicationMetrics] {
        Array(SystemMetricsLogic.sortedApplications(snapshot.applications, by: sortKey).prefix(SystemMetricsSampler.topApplicationLimit))
    }

    private func processRow(_ application: SystemApplicationMetrics) -> some View {
        HStack(spacing: 6) {
            Text(application.displayName)
                .font(EnergyTypography.Detail.label)
                .lineLimit(1)
                .truncationMode(.middle)
                .layoutPriority(1)
            Text(application.processCount > 1 ? "\(application.processCount) 个进程" : "1 个进程")
                .font(EnergyTypography.Detail.meta)
                .foregroundStyle(.tertiary)
                .fixedSize()
            Spacer(minLength: 4)
            Text(sortKey.valueText(of: application))
                .font(EnergyTypography.Detail.rowValue)
                .monospacedDigit()
                .fixedSize()
        }
        .padding(.vertical, 5)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(application.displayName)，\(application.processCountText)，\(sortKey.title) \(sortKey.valueText(of: application))")
    }

    // MARK: 脚注

    private var footnote: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("只读 · 本机采样 · 每 2 秒刷新 · 离开页面自动暂停")
                .font(EnergyTypography.Detail.meta)
                .foregroundStyle(.secondary)
            Text("不读取进程路径、PID、用户与硬件序列号；网络与磁盘速率取自在途累计值，可能因缓存对齐而有零点几秒的滞后。")
                .font(EnergyTypography.Detail.meta)
                .foregroundStyle(.tertiary)
                .fixedSize(horizontal: false, vertical: true)
            if let note = snapshot?.note {
                Text(note)
                    .font(EnergyTypography.Detail.meta)
                    .foregroundStyle(.tertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
