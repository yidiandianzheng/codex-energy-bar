import SwiftUI

/// 休息时可直接读依据。只有在知识库中主动点链接才会打开外部网页。
struct LessonEvidence: View {
    let tip: BreakTip
    let links: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 8) {
                Text(tip.topic).fontWeight(.semibold)
                if tip.surprising {
                    Text("反常识").fontWeight(.medium).foregroundStyle(EnergyVisualStyle.reminderAccent)
                }
                Spacer()
                Text("核对于 " + tip.reviewed).foregroundStyle(.secondary)
            }.font(EnergyTypography.Reminder.callout)
            Text(tip.title).font(EnergyTypography.Reminder.tipTitle)
            Text(tip.detail).font(EnergyTypography.Reminder.tipDetail).lineSpacing(4)
            Text(tip.explanation).font(EnergyTypography.Reminder.explanation).lineSpacing(5)
            Divider()
            Text("资料来源").font(EnergyTypography.Reminder.headline)
            ForEach(tip.sources, id: \.url) { source in
                let name = source.publisher + " · " + source.title
                if links {
                    Link(destination: source.url) {
                        Label(name, systemImage: "arrow.up.right.square")
                    }
                } else {
                    Text(name).foregroundStyle(.secondary)
                }
            }
            Text("一般健康科普。孕哺期、疾病或特殊饮食需求请遵循专业指导。")
                .font(EnergyTypography.Reminder.caption).foregroundStyle(.secondary)
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}

struct BreakLibraryView: View {
    let items: [BreakTip]
    @State private var query = ""
    @State private var topic = ""
    @State private var onlySurprises = false
    @State private var selection: String?

    private var results: [BreakTip] {
        items.filter { (topic.isEmpty || $0.topic == topic) &&
                       (!onlySurprises || $0.surprising) && $0.matches(query) }
    }

    var body: some View {
        let visible = results
        let current = visible.first { $0.id == selection } ?? visible.first
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("搜蛋白质、鸡蛋、青菜、咖啡因…", text: $query)
                    .textFieldStyle(.roundedBorder)
                Picker("主题", selection: $topic) {
                    Text("全部主题").tag("")
                    ForEach(Array(Set(items.map(\.topic))).sorted(), id: \.self) { Text($0).tag($0) }
                }.labelsHidden().frame(width: 117)
                Toggle("只看反常识", isOn: $onlySurprises).toggleStyle(.checkbox)
                Text("\(visible.count) 条").monospacedDigit().foregroundStyle(.secondary)
            }.padding(16)
            Divider()
            HStack(spacing: 0) {
                List(selection: Binding(get: { current?.id }, set: { selection = $0 })) {
                    ForEach(visible) { item in
                        VStack(alignment: .leading, spacing: 5) {
                            Text(item.topic + (item.surprising ? "  ·  反常识" : ""))
                                .font(EnergyTypography.Reminder.caption).foregroundStyle(.secondary)
                            Text(item.title).font(EnergyTypography.Reminder.body.weight(.medium)).lineLimit(2)
                        }
                        .padding(.vertical, 6).tag(item.id)
                    }
                }.listStyle(.sidebar).frame(width: 262)
                Divider()
                if let current {
                    ScrollView {
                        LessonEvidence(tip: current, links: true)
                            .textSelection(.enabled).padding(24).frame(maxWidth: .infinity, alignment: .leading)
                    }.id(current.id)
                } else {
                    Text(items.isEmpty ? "暂时无法加载知识库" : "没有匹配的条目，试试其他关键词或取消筛选。")
                        .foregroundStyle(.secondary).frame(maxWidth: .infinity)
                }
            }
        }.frame(minWidth: 760, minHeight: 470)
    }
}
