import SwiftUI

struct VideoConversionView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var paid: [String: String]
    @State private var credits: [String: String]
    @State private var error: String?
    @State private var annualChoice: String
    let suggestedPlan: LibTVAnnualPlan?
    let existing: [String: VideoCreditConversion]
    let saved: ([String: VideoCreditConversion], String) -> Void

    init(existing: [String: VideoCreditConversion], annualChoice: String, suggestedPlan: LibTVAnnualPlan?, saved: @escaping ([String: VideoCreditConversion], String) -> Void) {
        self.suggestedPlan = suggestedPlan
        _annualChoice = State(initialValue: annualChoice)
        self.existing = existing
        self.saved = saved
        _paid = State(initialValue: existing.mapValues { String($0.paidCNY) })
        _credits = State(initialValue: existing.mapValues { String($0.receivedCredits) })
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("充值换算").font(EnergyTypography.Detail.title)
            Text("输入同一笔充值的实付金额和到账总数。清除自填值后，有公开套餐的平台恢复参考折算。")
                .font(EnergyTypography.Detail.body).foregroundStyle(.secondary)
            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 12) {
                GridRow {
                    Text("平台")
                    Text("实付人民币（元）")
                    Text("到账积分 / 创作币")
                    Color.clear.frame(width: 38, height: 1)
                }.font(EnergyTypography.Detail.caption).foregroundStyle(.secondary)
                ForEach(VideoPlatformReading.loading) { platform in
                    GridRow {
                        Text(platform.railTitle).font(EnergyTypography.Detail.label)
                        TextField("金额", text: input($paid, platform.id))
                            .accessibilityLabel("\(platform.railTitle)实付人民币")
                        TextField(platform.balanceUnit, text: input($credits, platform.id))
                            .accessibilityLabel("\(platform.railTitle)到账\(platform.balanceUnit)")
                        Button("清除") { paid[platform.id] = ""; credits[platform.id] = "" }
                            .controlSize(.small).accessibilityLabel("清除\(platform.railTitle)换算")
                    }
                    if platform.id == "libtv" {
                        VStack(alignment: .leading, spacing: 4) {
                            Picker("LibTV 预算参考", selection: $annualChoice) {
                                Text(suggestedPlan.map { "同等级示例 · " + $0.label } ?? "自动 · 通用积分充值").tag("auto")
                                ForEach(LibTVAnnualPlan.all) { Text($0.label).tag($0.id) }
                                Text("通用积分充值").tag("topup")
                            }
                            let annual = annualChoice == "auto" ? suggestedPlan : LibTVAnnualPlan.all.first { $0.id == annualChoice }
                            if let annual {
                                Text(annual.details).fixedSize(horizontal: false, vertical: true)
                            }
                            Text("自填的实付金额与到账积分优先。")
                        }
                        .font(EnergyTypography.Detail.caption).foregroundStyle(.secondary).gridCellColumns(4)
                    }
                    if let reference = VideoPlatformReferencePrice.forPlatform(platform.id) {
                        HStack(alignment: .bottom, spacing: 5) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("参考 · \(reference.label)").fixedSize(horizontal: false, vertical: true)
                                Text("\(reference.ratio.paidCNY.formatted()) 元 / \(reference.ratio.receivedCredits.formatted()) \(platform.balanceUnit)")
                            }
                            Spacer(minLength: 2)
                            Link("\(reference.verifiedOn) 核对 ↗", destination: reference.sourceURL).fixedSize()
                        }
                        .font(EnergyTypography.Detail.caption).foregroundStyle(.secondary)
                        .gridCellColumns(4)
                    }
                }
            }.textFieldStyle(.roundedBorder)
            HStack(spacing: 5) {
                Link("积分单价交叉核验 · radar.guuguo.top", destination: VideoPlatformReferencePrice.crossCheckURL)
                Text("· 第三方聚合，每日巡检；调价以官网价目为准")
            }
            .font(EnergyTypography.Detail.caption).foregroundStyle(.secondary)
            if let error { Text(error).font(EnergyTypography.Detail.caption).foregroundStyle(EnergyVisualStyle.railLowBalanceAccent) }
            Divider()
            HStack {
                Button("取消") { dismiss() }.keyboardShortcut(.cancelAction)
                Spacer()
                Button("保存换算", action: save).keyboardShortcut(.defaultAction)
            }
        }.padding(EnergyVisualStyle.panelInset).frame(width: 510)
        .background(EnergyVisualStyle.panelBackground)
    }

    private func input(_ values: Binding<[String: String]>, _ key: String) -> Binding<String> {
        Binding(get: { values.wrappedValue[key] ?? "" }, set: { values.wrappedValue[key] = $0 })
    }

    private func save() {
        var updated = existing
        for platform in VideoPlatformReading.loading {
            let money = (paid[platform.id] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let received = (credits[platform.id] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if money.isEmpty && received.isEmpty {
                updated.removeValue(forKey: platform.id)
                continue
            }
            guard let cny = Double(money), cny.isFinite, cny > 0,
                  let points = Double(received), points.isFinite, points > 0 else {
                error = "\(platform.railTitle)的实付金额和到账数都需要大于零；清除该平台可将两项同时留空。"
                return
            }
            updated[platform.id] = VideoCreditConversion(paidCNY: cny, receivedCredits: points)
        }
        do {
            try VideoCreditConversionStore.save(updated, replacing: existing)
            saved(updated, annualChoice)
            dismiss()
        } catch { self.error = "保存失败：\(error.localizedDescription)" }
    }
}
