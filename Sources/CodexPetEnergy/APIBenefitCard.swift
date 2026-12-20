import SwiftUI

struct APIBenefitSnapshot: Codable {
    static let storageKey = "codex.apiBenefit.manualSnapshot.v1"

    static func load(from data: Data) -> Self? {
        try? JSONDecoder().decode(Self.self, from: data)
    }

    /// 竖条排版用：没登记（键不存在或已清空）就是 nil，不显示 API 行。
    static func stored(in defaults: UserDefaults = .standard) -> Self? {
        guard let data = defaults.data(forKey: storageKey) else { return nil }
        return load(from: data)
    }

    let organization: String
    let monthlyUSD: Decimal
    let remainingUSD: Decimal?
    let checkedAt: Date
    let expiresOn: Date?

    var monthlyRailText: String { "月 US$" + NSDecimalNumber(decimal: monthlyUSD).stringValue }

    func balanceRailText(at now: Date) -> String {
        guard let remainingUSD else { return "余额待核对" }
        let amount = "US$" + NSDecimalNumber(decimal: remainingUSD).stringValue
        return needsRecheck(at: now) ? "旧余额 " + amount : "核对时余 " + amount
    }

    func needsRecheck(at now: Date, calendar: Calendar = .current) -> Bool {
        guard now >= checkedAt,
              let limit = calendar.date(byAdding: .month, value: 1, to: checkedAt),
              now < limit else { return true }
        if let expiresOn {
            return now >= calendar.startOfDay(for: expiresOn)
        }
        // 未登记周期边界时，跨自然月后保守地要求重新核对。
        return !calendar.isDate(now, equalTo: checkedAt, toGranularity: .month)
    }
}

struct APIBenefitCard: View {
    @AppStorage(APIBenefitSnapshot.storageKey) private var saved = Data()
    @State private var editing = false
    @State private var organization = ""
    @State private var monthly = ""
    @State private var remaining = ""
    @State private var checkedAt = Date()
    @State private var hasExpiry = false
    @State private var expiresOn = Date()

    private var snapshot: APIBenefitSnapshot? {
        APIBenefitSnapshot.load(from: saved)
    }

    private static func amount(_ string: String) -> Decimal? {
        let value = string.trimmingCharacters(in: .whitespacesAndNewlines)
        guard value.range(of: #"^[0-9]{1,12}([.][0-9]{1,2})?$"#, options: .regularExpression) != nil else { return nil }
        return Decimal(string: value, locale: Locale(identifier: "en_US_POSIX"))
    }

    private var draft: APIBenefitSnapshot? {
        let org = organization.trimmingCharacters(in: .whitespacesAndNewlines)
        let balance = Self.amount(remaining)
        guard !org.isEmpty, let limit = Self.amount(monthly), limit > 0,
              remaining.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || balance != nil,
              balance.map({ $0 <= limit }) ?? true else { return nil }
        return APIBenefitSnapshot(organization: org, monthlyUSD: limit, remainingUSD: balance,
                                  checkedAt: checkedAt, expiresOn: hasExpiry ? expiresOn : nil)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Image(systemName: "creditcard").foregroundStyle(EnergyVisualStyle.computeAccent)
                Text("API 订阅权益").font(EnergyTypography.Detail.section)
                Spacer()
                if !editing {
                    Button(snapshot == nil ? "登记" : "更新") { beginEditing() }
                        .controlSize(.small)
                }
            }
            if editing {
                editor
            } else if let snapshot {
                TimelineView(.periodic(from: .now, by: 60)) { context in
                    details(snapshot, at: context.date)
                }
            } else {
                Text("尚未登记。可按官方赠额页面填写组织、每月额度和已核对的余额。")
            }
            Link("查看官方赠额 ↗", destination: URL(string: "https://platform.openai.com/settings/organization/billing/credit-grants")!)
            Text("首次到账可能按比例计算。到期日以官方页面中该笔赠额的记录为准。")
                .font(EnergyTypography.Detail.caption).foregroundStyle(.secondary)
        }
        .font(EnergyTypography.Detail.body)
        .fixedSize(horizontal: false, vertical: true)
        .padding(14).frame(maxWidth: .infinity, alignment: .leading).energyCardSurface()
    }

    private func details(_ record: APIBenefitSnapshot, at now: Date) -> some View {
        let stale = record.needsRecheck(at: now)
        return VStack(alignment: .leading, spacing: 5) {
            Text("组织 · " + record.organization)
            Text("每月额度 · " + record.monthlyUSD.formatted(.currency(code: "USD")))
            if let value = record.remainingUSD {
                Text((stale ? "当前余额待核对，上次为 " : "核对时剩余 · ") + value.formatted(.currency(code: "USD")))
                if !stale, value > 0, let end = record.expiresOn,
                   let days = Calendar.current.dateComponents([.day], from: Calendar.current.startOfDay(for: now), to: Calendar.current.startOfDay(for: end)).day,
                   (1...3).contains(days) {
                    Text("本期赠额将在 \(days) 天后到期").foregroundStyle(.secondary)
                }
                if !stale && value < 20 {
                    Text("登记余额低于 20 美元").foregroundStyle(.secondary)
                }
            } else {
                Text("剩余额度 · 待核对")
            }
            if let date = record.expiresOn {
                Text("本期到期日 · " + date.formatted(date: .abbreviated, time: .omitted))
            }
            Text("来源 · 本机手动登记\n核对时间 · " + record.checkedAt.formatted(date: .numeric, time: .shortened))
                .font(EnergyTypography.Detail.caption).foregroundStyle(.secondary)
        }
    }

    private var editor: some View {
        VStack(alignment: .leading, spacing: 6) {
            LabeledContent("组织") {
                TextField("官方页面中的组织名", text: $organization)
                    .onChange(of: organization) { _ in
                        remaining = ""
                        hasExpiry = false
                    }
            }
            LabeledContent("每月额度（美元）") {
                TextField("必填", text: $monthly)
            }
            LabeledContent("剩余（美元）") {
                TextField("可留空", text: $remaining)
            }
            DatePicker("资料核对时间", selection: $checkedAt, in: ...Date(), displayedComponents: [.date, .hourAndMinute])
            Toggle("登记本期到期日", isOn: $hasExpiry)
            if hasExpiry {
                DatePicker("本期到期日", selection: $expiresOn, displayedComponents: .date)
            }
            if snapshot == nil {
                Text("Personal 和 100 美元为填写示例，请对照自己的订阅页面确认。")
                    .font(EnergyTypography.Detail.caption).foregroundStyle(.secondary)
            }
            Text("填本笔赠额的余额，最多两位小数且不得超过每月额度。旧截图请选择当时的核对时间。")
                .font(EnergyTypography.Detail.caption).foregroundStyle(.secondary)
            HStack {
                Button("保存") {
                    if let draft, let data = try? JSONEncoder().encode(draft) {
                        saved = data
                        editing = false
                    }
                }.disabled(draft == nil)
                Button("取消") { editing = false }
                Spacer()
                if snapshot != nil {
                    Button("清空登记", role: .destructive) {
                        saved = Data()
                        editing = false
                    }
                }
            }.controlSize(.small)
        }.textFieldStyle(.roundedBorder)
    }

    private func beginEditing() {
        let record = snapshot
        organization = record?.organization ?? "Personal"
        monthly = record.map { NSDecimalNumber(decimal: $0.monthlyUSD).stringValue } ?? "100"
        remaining = ""
        checkedAt = Date()
        // 更新时重新确认周期，避免旧组织或上期的日期延用。
        hasExpiry = false
        expiresOn = Date()
        editing = true
    }
}
