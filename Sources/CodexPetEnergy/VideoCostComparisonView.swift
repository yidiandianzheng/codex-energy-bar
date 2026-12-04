import SwiftUI

struct VideoCostComparisonView: View {
    let selected: VideoBudgetRow
    let rows: [VideoBudgetRow]
    let count: Int
    let seconds: Int
    let ratios: [String: VideoCreditConversion]
    let defaultPlan: LibTVAnnualPlan

    @State private var testPlanID: String?
    @Environment(\.dismiss) private var dismiss

    private struct Scenario: Identifiable {
        let row: VideoBudgetRow
        let kind: String
        let title: String
        let detail: String
        let ratio: VideoCreditConversion?

        var id: String { row.id + "/" + kind }
        var amount: VideoCostComparison.Amount { VideoCostComparison.cost(for: row, using: ratio) }
    }

    private var plan: LibTVAnnualPlan {
        LibTVAnnualPlan.all.first { $0.id == testPlanID } ?? defaultPlan
    }

    private var specTitle: String {
        let suffix = selected.resolution.uppercased()
        return selected.model.uppercased().contains(suffix) ? selected.model : selected.model + " · " + suffix
    }

    private func scenarios(for row: VideoBudgetRow) -> [Scenario] {
        let libtv = row.platformID == VideoPlatformKind.libtv.rawValue
        var result: [Scenario] = []
        if libtv {
            result.append(Scenario(row: row, kind: "annual", title: "年费 · " + plan.label,
                                   detail: "", ratio: plan.ratio))
        }
        if let reference = VideoPlatformReferencePrice.forPlatform(row.platformID) {
            result.append(Scenario(row: row, kind: "reference", title: libtv ? "通用积分充值" : "官网参考折算",
                                   detail: reference.label, ratio: reference.ratio))
        }
        if let personal = ratios[row.platformID] {
            result.append(Scenario(row: row, kind: "personal", title: "我的充值",
                                   detail: "实付 ¥\(personal.paidCNY.formatted()) · 到账 \(personal.receivedCredits.formatted()) \(row.unit)",
                                   ratio: personal))
        } else if libtv || result.isEmpty {
            result.append(Scenario(row: row, kind: "personal", title: "我的充值",
                                   detail: "可在预算窗口设置充值换算", ratio: nil))
        }
        return result
    }

    private func baseline(in scenarios: [Scenario]) -> Scenario? {
        let available = scenarios.filter { $0.amount.batch != nil }
        let chosen = available.filter { $0.row.id == selected.id }
        return chosen.first { $0.kind == "annual" } ?? available.first { $0.kind == "annual" }
            ?? chosen.first { $0.kind == "personal" } ?? chosen.first
    }

    var body: some View {
        let offers = VideoCostComparison.offers(for: selected, in: rows)
        let candidates = offers.flatMap { scenarios(for: $0) }
        let base = baseline(in: candidates)
        let missing = VideoPlatformReading.loading.filter { platform in
            !offers.contains { $0.platformID == platform.id }
        }
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("价格对比测试").font(EnergyTypography.Detail.title)
                Spacer()
                Button("完成") { dismiss() }.keyboardShortcut(.cancelAction)
            }
            Text("\(specTitle) · 每条 \(seconds) 秒 · 共 \(count) 条")
                .font(EnergyTypography.Detail.section)

            VStack(alignment: .leading, spacing: 5) {
                HStack {
                    Picker("LibTV 年费档", selection: Binding(get: { plan.id }, set: { testPlanID = $0 })) {
                        ForEach(LibTVAnnualPlan.all) { Text($0.label).tag($0.id) }
                    }.fixedSize()
                    Text("仅本次测试").font(EnergyTypography.Detail.caption).foregroundStyle(.secondary)
                    Spacer()
                    Link("LibTV 官网", destination: LibTVAnnualPlan.sourceURL)
                }
                Text(plan.details).font(EnergyTypography.Detail.caption).foregroundStyle(.secondary)
            }
            .padding(10).energyCardSurface()

            HStack {
                Text("人民币估算").font(EnergyTypography.Detail.section)
                Spacer()
                Text(base.map { "整批差额基准 · \($0.row.platform) \($0.title)" } ?? "整批差额基准待核")
                    .font(EnergyTypography.Detail.caption).foregroundStyle(.secondary)
            }

            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0, pinnedViews: [.sectionHeaders]) {
                    Section {
                        ForEach(offers) { offer in
                            VStack(alignment: .leading, spacing: 3) {
                                Text(offer.platform).font(EnergyTypography.Detail.section)
                                Text(offer.source + (offer.perClip.map { " · 单条 \($0.formatted()) \(offer.unit)" } ?? ""))
                                    .font(EnergyTypography.Detail.caption).foregroundStyle(.secondary)
                            }.padding(.horizontal, 10).padding(.top, 8)
                            ForEach(scenarios(for: offer)) { candidate in
                                scenarioRow(candidate, baseline: base)
                            }
                            Divider()
                        }
                        if !missing.isEmpty {
                            Text(missing.map(\.railTitle).joined(separator: "、") + "缺少适用于本模型、分辨率和时长的当前报价。")
                                .font(EnergyTypography.Detail.caption).foregroundStyle(.secondary)
                                .padding(10)
                        }
                    } header: {
                        HStack(spacing: 8) {
                            Text("平台与折算方式").frame(maxWidth: .infinity, alignment: .leading)
                            amountColumn("单条")
                            amountColumn("整批")
                            amountColumn("整批差额")
                        }
                        .font(EnergyTypography.Detail.caption).foregroundStyle(.secondary)
                        .padding(.horizontal, 10).padding(.vertical, 7)
                        .background(Color(nsColor: .controlBackgroundColor))
                    }
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: EnergyVisualStyle.cardCornerRadius))
            .energyCardSurface()
        }
        .padding(EnergyVisualStyle.panelInset)
        .frame(width: 610, height: 430)
        .background(EnergyVisualStyle.panelBackground)
    }

    private func amountColumn(_ text: String) -> some View {
        Text(text).monospacedDigit().multilineTextAlignment(.trailing)
            .frame(width: 90, alignment: .trailing)
    }

    private func money(_ value: Double?, signed: Bool = false) -> String {
        guard let value else { return "待核" }
        let magnitude = abs(value)
        let format = magnitude > 0 && magnitude < 0.01
            ? magnitude.formatted(.number.precision(.significantDigits(1...3)))
            : magnitude.formatted(.number.precision(.fractionLength(2)))
        let sign = value < 0 ? "−" : (signed && value > 0 ? "+" : "")
        return sign + "¥" + format
    }

    private func scenarioRow(_ scenario: Scenario, baseline: Scenario?) -> some View {
        let amount = scenario.amount
        let delta = baseline.flatMap { amount.difference(from: $0.amount).batch }
        return HStack(alignment: .firstTextBaseline, spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(scenario.title)
                if !scenario.detail.isEmpty {
                    Text(scenario.detail).font(EnergyTypography.Detail.caption).foregroundStyle(.secondary)
                }
            }.frame(maxWidth: .infinity, alignment: .leading)
            amountColumn(money(amount.perClip))
            amountColumn(money(amount.batch))
            amountColumn(scenario.id == baseline?.id ? "基准" : money(delta, signed: true))
        }
        .font(EnergyTypography.Detail.label)
        .padding(.horizontal, 10).padding(.vertical, 6)
        .accessibilityElement(children: .combine)
    }
}
