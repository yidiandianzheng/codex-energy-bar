import AppKit
import Combine
import SwiftUI
import UniformTypeIdentifiers

@MainActor
final class VideoBudgetWindow {
    static let shared = VideoBudgetWindow()
    private var window: NSWindow?

    func show(store: EnergyStore) {
        if window == nil {
            let view = VideoBudgetView(snapshot: store.videoCompute, updates: store.$videoCompute.eraseToAnyPublisher(),
                                       refreshUpdates: store.$refreshingVideoPlatforms.eraseToAnyPublisher(),
                                       refresh: { Self.refreshQuotes(store, force: true) })
            let budget = NSWindow(contentViewController: NSHostingController(rootView: view))
            budget.title = "视频预算试算"
            budget.styleMask = [.titled, .closable, .resizable, .miniaturizable]
            budget.isReleasedWhenClosed = false
            budget.contentMinSize = NSSize(width: 640, height: 475)
            budget.setContentSize(NSSize(width: 838, height: 612))
            budget.center()
            window = budget
        }
        if window?.isVisible != true { Self.refreshQuotes(store, force: false) }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    private static func refreshQuotes(_ store: EnergyStore, force: Bool) {
        VideoHeatStore.shared.refresh(force: force)
        for kind in VideoPlatformKind.allCases where !store.refreshingVideoPlatforms.contains(kind) {
            store.retryVideoPlatform(kind)
        }
    }
}

struct VideoBudgetView: View {
    @State var snapshot: VideoComputeSnapshot
    let updates: AnyPublisher<VideoComputeSnapshot, Never>
    let refreshUpdates: AnyPublisher<Set<VideoPlatformKind>, Never>
    let refresh: () -> Void
    @State private var refreshing = Set<VideoPlatformKind>()
    @State private var imported: [VideoPriceEntry] = []
    @State private var ratios: [String: VideoCreditConversion] = [:]
    @State private var count = 12
    @State private var seconds = 8
    @State private var resolution = "all"
    @State private var platformFilter = "all"
    @ObservedObject private var heat = VideoHeatStore.shared
    @State private var expandedModels: Set<String> = []
    @State private var selectedID: String?
    @State private var importing = false
    @AppStorage("videoLibTVAnnualBasis.v1") private var annualChoice = "auto"
    @State private var editingRatios = false
    @State private var comparing: VideoBudgetRow?
    @State private var loadError: String?

    var body: some View {
        let catalog = VideoBudgetEngine.rows(snapshot: snapshot, imported: imported, count: count, seconds: seconds, resolution: "all")
        let resolutions = Set(catalog.map { $0.resolution.lowercased() }).subtracting(["all", "", "—"])
            .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
        let specifications = resolution == "all" ? catalog : VideoBudgetEngine.rows(snapshot: snapshot, imported: imported, count: count, seconds: seconds, resolution: resolution)
        let rows = platformFilter == "all" ? specifications : specifications.filter { $0.platformID == platformFilter }
        let order = VideoHeatOrder(ranks: heat.snapshot?.entries ?? [:])
        let groups = modelGroups(order.sorted(rows), order: order)
        let selected = groups.lazy.compactMap { group -> VideoBudgetRow? in
            if group.primary.id == selectedID { return group.primary }
            return expandedModels.contains(group.id) ? group.rows.first { $0.id == selectedID } : nil
        }.first ?? groups.first?.primary
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("制作计划").font(EnergyTypography.Detail.title)
                Spacer()
                Button("充值换算…") { if readRatios() { editingRatios = true } }
                Button("导入报价…") { if readPrices() { importing = true } }
                Button(action: refresh) {
                    Label(refreshing.isEmpty ? "刷新报价" : "读取中（\(refreshing.count)）",
                          systemImage: "arrow.clockwise")
                }.disabled(!refreshing.isEmpty)
            }
            HStack(spacing: 18) {
                Stepper("计划 \(count) 条", value: $count, in: 1...Int.max)
                Stepper("每条 \(seconds) 秒", value: $seconds, in: 1...Int.max)
                Spacer()
            }.font(EnergyTypography.Detail.label).monospacedDigit()
            if let loadError {
                Text(loadError).font(EnergyTypography.Detail.caption).foregroundStyle(EnergyVisualStyle.railLowBalanceAccent)
            }
            Divider()
            HStack {
                Text("模型热度排行").font(EnergyTypography.Detail.title)
                Spacer()
                Picker("平台", selection: $platformFilter) {
                    Text("全部平台").tag("all")
                    ForEach(VideoPlatformReading.loading) { Text($0.railTitle).tag($0.id) }
                }.labelsHidden().pickerStyle(.menu).fixedSize().accessibilityLabel("平台")
                if resolutions.count <= 4 {
                    filterPicker(resolutions).pickerStyle(.segmented).fixedSize()
                } else {
                    filterPicker(resolutions).pickerStyle(.menu).fixedSize()
                }
            }
            HStack(spacing: 5) {
                Link("OpenRouter 近 7 天视频请求量", destination: URL(string: "https://openrouter.ai/rankings/video")!)
                if let snapshot = heat.snapshot {
                    Text("· 截至 " + snapshot.through)
                }
                if heat.loading { Text("· 正在更新") }
                if heat.failed { Text(heat.snapshot == nil ? "· 暂时无法读取" : "· 本次更新失败") }
            }
            .font(EnergyTypography.Detail.caption).foregroundStyle(.secondary)
            HStack(spacing: 5) {
                Link("积分单价交叉核验 · radar.guuguo.top", destination: VideoPlatformReferencePrice.crossCheckURL)
                Text("· 第三方聚合，每日巡检；调价以官网价目为准")
            }
            .font(EnergyTypography.Detail.caption).foregroundStyle(.secondary)
            ScrollView {
                LazyVStack(spacing: 0, pinnedViews: [.sectionHeaders]) {
                    Section(header: tableHeader) {
                        ForEach(groups) { group in
                            HStack(spacing: 0) {
                                if group.rows.count > 1 {
                                    let expanded = expandedModels.contains(group.id)
                                    Button {
                                        if expanded {
                                            expandedModels.remove(group.id)
                                            if group.rows.contains(where: { $0.id == selected?.id }) { selectedID = group.primary.id }
                                        }
                                        else { expandedModels.insert(group.id) }
                                    } label: {
                                        Image(systemName: expanded ? "chevron.down" : "chevron.right")
                                            .frame(width: 28, height: 32).contentShape(Rectangle())
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityLabel("\(expanded ? "收起" : "展开")\(modelTitle(group.primary))的 \(group.rows.count) 档报价")
                                } else {
                                    Color.clear.frame(width: 28).accessibilityHidden(true)
                                }
                                selectableRow(group.primary, selected: selected, rank: group.rank, count: group.rows.count)
                            }
                            Divider()
                            if expandedModels.contains(group.id) {
                                ForEach(group.rows.filter { $0.id != group.primary.id }) { row in
                                    selectableRow(row, selected: selected, rank: nil, count: 0).padding(.leading, 28)
                                    Divider()
                                }
                            }
                        }
                        if rows.isEmpty { Text("此规格暂无报价").padding() }
                    }
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: EnergyVisualStyle.cardCornerRadius))
            .energyCardSurface()
            if let selected { detail(selected) }
        }
        .padding(EnergyVisualStyle.panelInset)
        .background(EnergyVisualStyle.panelBackground)
        .frame(minWidth: 640, minHeight: 475)
        .onReceive(updates) { snapshot = $0 }
        .onReceive(refreshUpdates) { refreshing = $0 }
        .onAppear { _ = readPrices(); _ = readRatios() }
        .onChange(of: resolutions) { options in
            if resolution != "all", !options.contains(resolution) { resolution = "all" }
        }
        .sheet(isPresented: $importing) { VideoPriceImportView(existing: imported) { imported = $0 } }
        .sheet(isPresented: $editingRatios) {
            VideoConversionView(existing: ratios, annualChoice: annualChoice, suggestedPlan: suggestedAnnualPlan) { values, choice in
                ratios = values
                annualChoice = choice
            }
        }
        .sheet(item: $comparing) { row in
            VideoCostComparisonView(selected: row, rows: catalog, count: count, seconds: seconds,
                                    ratios: ratios, defaultPlan: accountAnnualPlan ?? LibTVAnnualPlan.standard)
        }
    }

    private var tableHeader: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Text("平台 / 模型规格").frame(maxWidth: .infinity, alignment: .leading)
                amountColumn(Text("计费单价"))
                amountColumn(Text("单条 · \(seconds) 秒"))
                amountColumn(Text("整批 · \(count) 条"))
            }
            .font(EnergyTypography.Detail.caption).foregroundStyle(.secondary)
            .padding(.horizontal, 12).padding(.vertical, 8)
            Divider()
        }.background(Color(nsColor: .controlBackgroundColor))
    }

    private func filterPicker(_ options: [String]) -> some View {
        Picker("分辨率", selection: $resolution) {
            Text("全部规格").tag("all")
            ForEach(options, id: \.self) { Text($0.uppercased()).tag($0) }
        }.labelsHidden().accessibilityLabel("分辨率")
    }

    private func amountColumn<Content: View>(_ content: Content) -> some View {
        content.frame(width: 97, alignment: .trailing)
    }

    private func modelTitle(_ row: VideoBudgetRow) -> String {
        let suffix = " " + row.resolution
        if !row.resolution.isEmpty, row.model.lowercased().hasSuffix(suffix.lowercased()) {
            return String(row.model.dropLast(suffix.count))
        }
        let draftSuffix = suffix + "（Draft）"
        if row.model.lowercased().hasSuffix(draftSuffix.lowercased()) {
            return String(row.model.dropLast(draftSuffix.count)) + "（Draft）"
        }
        return row.model
    }

    private func spec(_ row: VideoBudgetRow) -> String {
        [row.platform, ["—", "all", ""].contains(row.resolution.lowercased()) ? nil : row.resolution.uppercased(),
         row.clipSeconds.map { "\($0) 秒档" }].compactMap { $0 }.joined(separator: " · ")
    }

    private struct ModelGroup: Identifiable {
        let id: String
        let primary: VideoBudgetRow
        let rows: [VideoBudgetRow]
        let rank: Int?
    }

    private func modelGroups(_ rows: [VideoBudgetRow], order: VideoHeatOrder) -> [ModelGroup] {
        let grouped = Dictionary(grouping: rows) { order.modelKey(for: $0) }
        var seen = Set<String>()
        return rows.compactMap { row in
            let key = order.modelKey(for: row)
            guard seen.insert(key).inserted, let offers = grouped[key] else { return nil }
            let primary = offers.first { $0.resolution.lowercased() == "720p" && $0.perClip != nil }
                ?? offers.first { $0.perClip != nil } ?? row
            return ModelGroup(id: key, primary: primary, rows: offers, rank: order.rank(for: primary))
        }
    }

    private func selectableRow(_ row: VideoBudgetRow, selected: VideoBudgetRow?, rank: Int?, count: Int) -> some View {
        Button { selectedID = row.id } label: {
            priceRow(row, selected: row.id == selected?.id, rank: rank, count: count)
        }.buttonStyle(.plain)
        .accessibilityAddTraits(row.id == selected?.id ? .isSelected : [])
    }

    private func priceRow(_ row: VideoBudgetRow, selected: Bool, rank: Int?, count: Int) -> some View {
        HStack(spacing: 10) {
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: selected ? "largecircle.fill.circle" : "circle").foregroundStyle(.secondary)
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        if let rank { Text("#\(rank)").monospacedDigit().foregroundStyle(.secondary) }
                        Text(modelTitle(row))
                        if count > 1 { Text("\(count) 档").font(EnergyTypography.Detail.caption).foregroundStyle(.secondary) }
                    }.font(EnergyTypography.Detail.section)
                    Text([spec(row), conversionLabel(row), count > 0 && rank == nil && heat.snapshot != nil && !row.id.hasPrefix("missing:") ? "暂无排名" : nil].compactMap { $0 }.joined(separator: " · ")).font(EnergyTypography.Detail.caption).foregroundStyle(.secondary)
                }
            }.frame(maxWidth: .infinity, alignment: .leading)
            amountColumn(amount(row.unitRate, row: row, suffix: row.billingBasis == "clip" ? "/条" : "/秒"))
            amountColumn(amount(row.perClip, row: row))
            amountColumn(amount(row.firstRound, row: row))
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
        .background(selected ? EnergyVisualStyle.selectedFill : .clear)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    private var accountAnnualPlan: LibTVAnnualPlan? {
        if annualChoice == "topup" { return nil }
        if let saved = LibTVAnnualPlan.all.first(where: { $0.id == annualChoice }) { return saved }
        return suggestedAnnualPlan
    }

    private var suggestedAnnualPlan: LibTVAnnualPlan? {
        LibTVAnnualPlan.matching(snapshot.platform("libtv")?.plan)
    }

    private func ratio(_ row: VideoBudgetRow) -> VideoCreditConversion? {
        ratios[row.platformID] ?? (row.platformID == "libtv" ? accountAnnualPlan?.ratio : nil)
            ?? VideoPlatformReferencePrice.forPlatform(row.platformID)?.ratio
    }

    private func conversionLabel(_ row: VideoBudgetRow) -> String {
        if row.id.hasPrefix("missing:") { return "可导入价目" }
        if ratios[row.platformID] != nil { return "我的充值" }
        if row.platformID == "libtv", accountAnnualPlan != nil { return "年费参考" }
        return ratio(row) == nil ? "人民币待设置" : "参考折算"
    }

    private func amount(_ credits: Double?, row: VideoBudgetRow, suffix: String = "") -> some View {
        VStack(alignment: .trailing, spacing: 3) {
            Text(credits.map { "\(value($0)) \(row.unit)\(suffix)" } ?? "待核")
                .font(EnergyTypography.Detail.label)
            Text(ratio(row)?.yuan(for: credits).map { "¥\(currency($0, isRate: !suffix.isEmpty))\(suffix)" } ?? "—")
                .font(EnergyTypography.Detail.caption).foregroundStyle(.secondary)
        }.monospacedDigit().multilineTextAlignment(.trailing).fixedSize(horizontal: false, vertical: true)
    }

    private func value(_ amount: Double) -> String {
        amount.formatted(.number.precision(.significantDigits(1...10)))
    }

    private func currency(_ amount: Double, isRate: Bool) -> String {
        if amount > 0, amount < 0.01 {
            return amount.formatted(.number.precision(.significantDigits(1...3)))
        }
        return isRate ? amount.formatted(.number.precision(.fractionLength(0...4)))
                      : amount.formatted(.number.precision(.fractionLength(2)))
    }

    private func detail(_ row: VideoBudgetRow) -> some View {
        let alert = VideoPlatformReading.alert(for: row.platformID, personal: ratios[row.platformID])
        let balance = row.currentBalance.map(value) ?? "—"
        return VStack(alignment: .leading, spacing: 5) {
            HStack(alignment: .firstTextBaseline) {
                Text("\(modelTitle(row)) · \(spec(row))").font(EnergyTypography.Detail.section)
                Button("价格对比测试…") { comparing = row }
                    .controlSize(.small)
                    .disabled(row.id.hasPrefix("missing:"))
                Spacer(minLength: 6)
                if let remaining = row.remaining, remaining < 0 {
                    Text("首轮缺 \(value(-remaining)) \(row.unit)").foregroundStyle(EnergyVisualStyle.railLowBalanceAccent)
                } else {
                    Text(row.redoCount.map { "可重做 \($0) 条" } ?? "重做余量待确认")
                }
            }
            HStack {
                Text("余额 \(alert?.display(balance, amount: row.currentBalance) ?? balance) \(row.unit)")
                    .foregroundStyle(alert?.isLow(row.currentBalance) == true ? EnergyVisualStyle.railLowBalanceAccent : Color.primary)
                Text("·   首轮后 \(row.remaining.map(value) ?? "—") \(row.unit)")
                if let balance = row.currentBalance, balance > 0, let total = row.firstRound, total <= balance {
                    Text("·   首轮占 \((total / balance).formatted(.percent.precision(.fractionLength(0))))")
                }
                Spacer(minLength: 4)
                if ratio(row) == nil {
                    Button("设置充值比例以查看人民币") { if readRatios() { editingRatios = true } }
                        .controlSize(.small)
                }
            }
            if row.unitRate != nil, let reference = VideoPlatformReferencePrice.forPlatform(row.platformID), ratios[row.platformID] == nil {
                if row.platformID == "libtv", let annual = accountAnnualPlan {
                    Text("人民币按 LibTV " + annual.label + (annualChoice == "auto" ? "（同等级示例）" : "") + "年费折算，假设配额用足。").foregroundStyle(.secondary)
                } else {
                    Text("人民币按\(reference.label)参考折算").foregroundStyle(.secondary)
                }
            }
            if row.id.hasPrefix("missing:") {
                Text("\(row.platform)此规格暂无可用报价，可从「导入报价」补充价目。")
                    .foregroundStyle(.secondary)
            }
            Text([row.source, row.quotedAt.map { "读取于 " + VideoComputeText.dateTime($0) } ?? (row.id.hasPrefix("official:") ? "读取时间待核" : nil), row.note]
                .compactMap { $0 }.joined(separator: " · ")).foregroundStyle(.secondary)
        }
        .font(EnergyTypography.Detail.caption).monospacedDigit()
        .padding(.horizontal, 14).padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading).energyCardSurface()
    }

    private func readPrices() -> Bool {
        do { imported = try VideoPriceImport.load(); loadError = nil; return true }
        catch { loadError = "本地报价读取失败：\(error.localizedDescription)"; return false }
    }

    private func readRatios() -> Bool {
        do { ratios = try VideoCreditConversionStore.load(); return true }
        catch { loadError = "充值换算读取失败：\(error.localizedDescription)"; return false }
    }
}

private struct VideoPriceImportView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var baseline: [VideoPriceEntry]
    @State private var draft = ""
    @State private var preview: VideoPricePreview?
    @State private var errorMessage: String?
    let saved: ([VideoPriceEntry]) -> Void

    init(existing: [VideoPriceEntry], saved: @escaping ([VideoPriceEntry]) -> Void) {
        _baseline = State(initialValue: existing)
        self.saved = saved
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("导入模型报价").font(EnergyTypography.Detail.title)
            Text("选择 UTF-8 CSV 文件，或从 Excel 复制带表头的单元格。预览后可确认保存到本机。")
                .font(EnergyTypography.Detail.body).foregroundStyle(.secondary)
            HStack {
                Button("选择文件…", action: chooseFile)
                Button("粘贴 Excel 内容") {
                    guard let contents = NSPasteboard.general.string(forType: .string) else {
                        errorMessage = "剪贴板中没有表格文本。"
                        preview = nil
                        return
                    }
                    replaceDraft(contents)
                }
                Button("复制 CSV 模板") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(VideoPriceImport.template, forType: .string)
                }
            }
            TextEditor(text: $draft)
                .font(EnergyTypography.Detail.body)
                .frame(minHeight: 90, maxHeight: 165)
                .border(EnergyVisualStyle.strongHairline)
                .accessibilityLabel("报价表内容")
                .onChange(of: draft) { _ in preview = nil; errorMessage = nil }
            if let errorMessage {
                Text(errorMessage).font(EnergyTypography.Detail.body).foregroundStyle(EnergyVisualStyle.pricingRed)
            }
            if let preview {
                Text("新增 \(preview.added) 条 · 更新 \(preview.changed) 条 · 相同 \(preview.unchanged) 条")
                    .font(EnergyTypography.Detail.section)
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 5) {
                        ForEach(Array(preview.errors.enumerated()), id: \.offset) { _, message in
                            Text(message).foregroundStyle(EnergyVisualStyle.pricingRed)
                        }
                        ForEach(Array(preview.changes.enumerated()), id: \.offset) { _, message in
                            Text(message)
                        }
                    }.frame(maxWidth: .infinity, alignment: .leading)
                }
                .font(EnergyTypography.Detail.body)
            }
            Spacer(minLength: 0)
            HStack {
                Button("取消") { dismiss() }.keyboardShortcut(.cancelAction)
                Spacer()
                Button("预览变更", action: makePreview).disabled(draft.isEmpty)
                Button("确认保存", action: savePreview)
                    .disabled(preview == nil || preview?.errors.isEmpty != true || (preview.map { $0.added + $0.changed } ?? 0) == 0)
            }
        }.padding(20).frame(width: 600, height: 440)
    }

    private func makePreview() {
        do {
            baseline = try VideoPriceImport.load()
            preview = VideoPriceImport.preview(draft, existing: baseline)
            errorMessage = nil
        } catch {
            preview = nil
            errorMessage = "读取本地报价失败：\(error.localizedDescription)"
        }
    }

    private func savePreview() {
        guard let preview, preview.errors.isEmpty else { return }
        do {
            try VideoPriceImport.save(preview.merged, replacing: baseline)
            saved(preview.merged)
            dismiss()
        } catch {
            self.preview = nil
            errorMessage = "保存失败：\(error.localizedDescription)。请重新预览。"
        }
    }

    private func replaceDraft(_ text: String) {
        preview = nil
        guard text.utf8.count <= VideoPriceImport.maximumInputBytes else {
            errorMessage = "报价表超过 1 MiB，请拆分后导入。"
            return
        }
        draft = text
        errorMessage = nil
    }

    private func chooseFile() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.commaSeparatedText, .tabSeparatedText, .plainText]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        let completion: (NSApplication.ModalResponse) -> Void = { response in
            guard response == .OK, let url = panel.url else { return }
            do {
                let file = try FileHandle(forReadingFrom: url)
                defer { try? file.close() }
                let bytes = try file.read(upToCount: VideoPriceImport.maximumInputBytes + 1) ?? Data()
                guard bytes.count <= VideoPriceImport.maximumInputBytes else {
                    preview = nil
                    errorMessage = "报价表超过 1 MiB，请拆分后导入。"
                    return
                }
                guard let content = String(data: bytes, encoding: .utf8) else {
                    preview = nil
                    errorMessage = "请从 Excel 另存为 UTF-8 CSV 后再导入。"
                    return
                }
                replaceDraft(content)
            } catch {
                preview = nil
                errorMessage = "读取文件失败：\(error.localizedDescription)"
            }
        }
        if let window = NSApp.keyWindow { panel.beginSheetModal(for: window, completionHandler: completion) }
        else { panel.begin(completionHandler: completion) }
    }
}
