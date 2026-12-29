import SwiftUI
import AppKit
import UniformTypeIdentifiers
import AVFoundation

@MainActor
final class AppRelease: ObservableObject {
    struct Release: Decodable {
        struct Asset: Decodable { let name: String }
        let tag_name: String
        let draft, prerelease: Bool
        let assets: [Asset]
        let body: String?
    }
    private let repository, version, prefix: String
    private var timer: Timer?
    private var handler: ((Bool) -> Void)?
    private var panel: NSWindow?
    @Published private(set) var available = false
    @Published private var status = "尚未检查"
    @Published private var busy = false
    @Published private var selected: Release?
    init(repository: String, version: String, assetPrefix: String = "") {
        self.repository = repository
        self.version = version
        self.prefix = assetPrefix
    }
    static func numbers(_ tag: String) -> [Int]? {
        let value = tag.first?.lowercased() == "v" ? String(tag.dropFirst()) : tag
        let parts = value.split(separator: ".", omittingEmptySubsequences: false)
        let result = parts.compactMap { part -> Int? in
            guard part.allSatisfy({ $0.isASCII && $0.isNumber }) else { return nil }
            return Int(part)
        }
        return result.count == parts.count && !result.isEmpty ? result : nil
    }
    static func newer(_ left: String, than right: String) -> Bool {
        guard let a = numbers(left), let b = numbers(right) else { return false }
        for i in 0..<max(a.count,b.count) {
            let x = i < a.count ? a[i] : 0, y = i < b.count ? b[i] : 0
            if x != y { return x > y }
        }
        return false
    }
    func latest(_ entries: [Release]) -> Release? {
        entries.filter { r in
            !r.draft && !r.prerelease && Self.numbers(r.tag_name) != nil &&
            (prefix.isEmpty || r.assets.contains { $0.name.hasPrefix(prefix) && ["zip","dmg","pkg"].contains(($0.name as NSString).pathExtension.lowercased()) })
        }.max { Self.newer($1.tag_name, than: $0.tag_name) }
    }
    func start(automatic: Bool = true, _ change: @escaping (Bool) -> Void) {
        stop()
        handler = change
        if automatic { check() }
        automaticEnabled = automatic
        schedule()
    }
    private var automaticEnabled = false
    private func schedule() {
        timer?.invalidate()
        guard automaticEnabled, !repository.isEmpty else { return }
        timer = Timer.scheduledTimer(withTimeInterval: selected == nil ? 900 : 21600, repeats: false) { [weak self] _ in
            Task { @MainActor in self?.check() }
        }
    }
    func stop() { automaticEnabled = false; timer?.invalidate(); timer = nil }
    func check() {
        guard !busy else { return }
        guard repository.range(of: #"^[A-Za-z0-9_-]+/[A-Za-z0-9_.-]+$"#,options:.regularExpression) != nil,
              let url = URL(string:"https://api.github.com/repos/\(repository)/releases?per_page=100"),
              Self.numbers(version) != nil else { status = "尚未配置有效发布源或版本"; return }
        busy = true
        Task {
            defer { busy = false; schedule() }
            do {
                var request = URLRequest(url:url, cachePolicy:.reloadIgnoringLocalCacheData, timeoutInterval:15)
                request.setValue("AppSupportKit", forHTTPHeaderField:"User-Agent")
                let (data,response) = try await URLSession.shared.data(for:request)
                guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
                let entries = try JSONDecoder().decode([Release].self, from:data)
                selected = latest(entries)
                available = selected.map { Self.newer($0.tag_name,than:version) } ?? false
                status = selected.map { available ? "可更新至 " + $0.tag_name : "当前已是最新版本" } ?? "未找到适用的正式版"
                handler?(available)
            } catch { status = "检查失败，请稍后重试" }
        }
    }
    func show() {
        if panel == nil {
            panel = AppSupport.window("版本更新", ReleaseView(source:self))
        }
        AppSupport.present(panel)
        if selected == nil { check() }
    }
    private struct ReleaseView: View {
        @ObservedObject var source: AppRelease
        var body: some View {
            VStack(alignment:.leading,spacing:14) {
                Text("当前版本 " + source.version).font(EnergyTypography.Reminder.heading)
                Text(source.busy ? "正在检查…" : source.status)
                if let entry = source.selected {
                    ScrollView { Text(verbatim: entry.body ?? "暂无说明").textSelection(.enabled).frame(maxWidth:.infinity,alignment:.leading) }
                    if source.available, let link = URL(string:"https://github.com/\(source.repository)/releases/tag/\(entry.tag_name)") {
                        Link("查看发布页与安装包 ↗", destination:link)
                    }
                }
                Button("检查更新") { source.check() }.disabled(source.busy)
            }.padding(22).frame(width:460,height:330,alignment:.topLeading)
        }
    }
}

@MainActor
enum AppSupport {
    private static var windows: [String:NSWindow] = [:]
    static func window<V:View>(_ title:String,_ view:V) -> NSWindow {
        let w = NSWindow(contentViewController:NSHostingController(rootView:view))
        w.title = title
        w.isReleasedWhenClosed = false
        w.center()
        return w
    }
    static func present(_ w:NSWindow?) {
        NSApp.activate(ignoringOtherApps:true)
        w?.makeKeyAndOrderFront(nil)
    }
    @ViewBuilder static func badge(available:Bool) -> some View {
        if available { HStack(spacing:4) { Circle().fill(.red).frame(width:7,height:7); Text("可更新").font(EnergyTypography.Reminder.caption) } }
    }
    static func feedback(appID:String,version:String,module:String) {
        if windows[appID] == nil {
            windows[appID] = window("意见反馈", FeedbackView(appID:appID,version:version,module:module))
        }
        present(windows[appID])
    }
}

struct SupportNote: Codable, Identifiable {
    static let states = ["待整理","已采纳","处理中","已解决","暂缓"]
    static let kinds = ["功能建议","使用异常","界面优化","其他"]
    static let levels = ["不影响使用","有些影响","无法使用"]
    var id = UUID()
    var created = Date()
    var appID, module, kind, impact, message, expected, system: String
    var image: Data?
    var voice: Data?
    var state = "待整理"
    func validate(for product:String) throws {
        guard appID == product, Self.states.contains(state), Self.kinds.contains(kind), Self.levels.contains(impact),
              module.count <= 100, system.count <= 200, expected.count <= 500, message.count <= 1600,
              !message.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty || voice?.isEmpty == false,
              (image?.count ?? 0) <= 10000000, (voice?.count ?? 0) <= 12582912
        else { throw CocoaError(.fileReadCorruptFile) }
    }
    var summary:String {
        [appID, module, kind, impact, message, expected, system, state, id.uuidString].filter{ !$0.isEmpty }.joined(separator:"\n")
    }
}
struct SupportStore {
    let appID:String
    var root = FileManager.default.urls(for:.applicationSupportDirectory,in:.userDomainMask)[0]
    var folder:URL { root.appendingPathComponent("AppSupportKit").appendingPathComponent(Data(appID.utf8).map{String(format:"%02x",$0)}.joined()) }
    func path(_ id:UUID) -> URL { folder.appendingPathComponent(id.uuidString+".json") }
    func load() throws -> [SupportNote] {
        try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
        return try FileManager.default.contentsOfDirectory(at:folder,includingPropertiesForKeys:nil)
            .filter { $0.pathExtension == "json" }.map { url in
                let note = try read(url)
                guard note.id.uuidString == url.deletingPathExtension().lastPathComponent else { throw CocoaError(.fileReadCorruptFile) }
                return note
            }.sorted { $0.created > $1.created }
    }
    func read(_ url:URL) throws -> SupportNote {
        guard (try url.resourceValues(forKeys:[.fileSizeKey]).fileSize ?? Int.max) <= 31000000 else { throw CocoaError(.fileReadTooLarge) }
        let note = try JSONDecoder().decode(SupportNote.self,from:Data(contentsOf:url))
        try note.validate(for:appID)
        return note
    }
    func write(_ note:SupportNote, adding:Bool = true) throws {
        try note.validate(for:appID)
        let data = try JSONEncoder().encode(note)
        try data.write(to:path(note.id),options:adding ? .withoutOverwriting : .atomic)
    }
}

private struct FeedbackView: View {
    let appID, version, module:String
    @State private var history = false
    @State private var area = ""
    @State private var kind = SupportNote.kinds[0]
    @State private var impact = SupportNote.levels[0]
    @State private var message = ""
    @State private var expected = ""
    @State private var hint = "仅保存在本机。请先遮挡截图中的隐私，导出后自行发送。"
    @State private var meta = true
    @State private var image:Data?
    @State private var voice:Data?
    @State private var notes:[SupportNote] = []
    @State private var filter = "全部"
    @State private var player:AVAudioPlayer?
    @State private var removing:SupportNote?
    private var store:SupportStore { SupportStore(appID:appID) }
    private func perform(_ success:String, _ action:() throws -> Void) {
        do { try action(); notes = try store.load(); hint = success }
        catch { hint = "操作未完成，请检查文件、内容或存储权限。"+error.localizedDescription }
    }
    private func pick(_ types:[UTType], _ action:(URL)throws->Void) {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = types
        if panel.runModal() == .OK, let url = panel.url { perform("已载入本机。"){try action(url)} }
    }
    private func play(_ data:Data) {
        do { player = try AVAudioPlayer(data:data); player?.play() } catch { hint = "无法播放该录音。" }
    }
    private var form:some View {
        VStack(alignment:.leading,spacing:12) {
            TextField("所属模块",text:$area)
            HStack {
                Picker("类型",selection:$kind) { ForEach(SupportNote.kinds,id:\.self){Text($0)} }
                Picker("影响",selection:$impact) { ForEach(SupportNote.levels,id:\.self){Text($0)} }
            }
            Text("请描述建议或复现步骤，也可选择录音文件")
            TextEditor(text:$message).frame(height:100).border(Color.secondary.opacity(0.25))
            TextField("期望结果（选填）",text:$expected)
            HStack {
                Button("添加截图"){pick([.jpeg,.png]){ url in
                    let data = try Data(contentsOf:url,options:.mappedIfSafe)
                    guard data.count <= 10000000, NSImage(data:data) != nil else { throw CocoaError(.fileReadCorruptFile) }
                    image = data
                }}
                if let image,let preview = NSImage(data:image) {
                    Image(nsImage:preview).resizable().scaledToFit().frame(width:54,height:42)
                    Button("移除截图"){self.image=nil}
                }
                Button("选择录音"){pick([.audio]){ url in
                    let data = try Data(contentsOf:url,options:.mappedIfSafe)
                    guard data.count <= 12582912 else { throw CocoaError(.fileReadTooLarge) }
                    _ = try AVAudioPlayer(data:data)
                    voice = data
                }}
                if let voice { Button("播放"){play(voice)}; Button("移除录音"){player?.stop();self.voice=nil} }
            }
            Toggle("附上软件版本及系统",isOn:$meta)
            HStack {
                Text("\(message.count)/1600").foregroundStyle(.secondary)
                Spacer()
                Button("保存到本机"){
                    let note = SupportNote(appID:appID,module:area.isEmpty ? "其他" : area,kind:kind,impact:impact,message:message,expected:expected,system:meta ? version+" · "+ProcessInfo.processInfo.operatingSystemVersionString : "",image:image,voice:voice)
                    perform("已保存到本机。请导出本条，再自行发送。"){
                        try store.write(note)
                        message=""; expected=""; image=nil; voice=nil; filter="全部"; history=true
                    }
                }.buttonStyle(.borderedProminent).disabled((message.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty && voice == nil) || message.count>1600 || expected.count>500)
            }
        }
    }
    private func row(_ note:SupportNote) -> some View {
        VStack(alignment:.leading,spacing:7){
            Text(note.module+" · "+note.kind+" · "+note.impact).bold()
            Text(note.created.formatted()+"  "+note.system).font(EnergyTypography.Reminder.caption)
            Text(verbatim:note.message).textSelection(.enabled)
            if !note.expected.isEmpty {Text("期望结果  "+note.expected)}
            if let data=note.image,let preview=NSImage(data:data){ Image(nsImage:preview).resizable().scaledToFit().frame(maxHeight:170) }
            HStack {
                Menu(note.state){ForEach(SupportNote.states,id:\.self){state in Button(state){
                    var changed=note; changed.state=state
                    perform("状态已更新。"){try store.write(changed,adding:false)}
                }}}.frame(width:108)
                if let data=note.voice {Button("播放"){play(data)}}
                Button("复制文字"){NSPasteboard.general.clearContents();NSPasteboard.general.setString(note.summary,forType:.string)}
                Button("导出本条"){
                    let panel=NSSavePanel();panel.allowedContentTypes=[.json];panel.nameFieldStringValue="反馈-"+note.id.uuidString+".json"
                    if panel.runModal() == .OK,let url=panel.url {perform("已导出，包含所附图片与录音。"){try JSONEncoder().encode(note).write(to:url,options:.atomic)}}
                }
                Button("删除"){removing=note}
            }
            Divider()
        }.frame(maxWidth:.infinity,alignment:.leading)
    }
    var body:some View {
        VStack(alignment:.leading,spacing:14){
            Picker("",selection:$history){Text("写反馈").tag(false);Text("反馈记录").tag(true)}.pickerStyle(.segmented).labelsHidden()
            if history {
                HStack {
                    Picker("状态",selection:$filter){ForEach(["全部"]+SupportNote.states,id:\.self){Text($0)}}
                    Button("导入反馈"){pick([.json]){url in
                        var note=try store.read(url);note.state=SupportNote.states[0]
                        try store.write(note);filter="全部"
                    }}
                }
                ScrollView {LazyVStack(alignment:.leading){
                    if notes.isEmpty {Text("暂无本机记录")}
                    ForEach(notes.filter{filter=="全部" || $0.state==filter}) {note in row(note)}
                }}
            } else { form }
            Spacer(minLength:0)
            Text(hint).font(EnergyTypography.Reminder.callout).foregroundStyle(.secondary)
        }.padding(20).frame(width:560,height:520)
        .onAppear{area=module;perform(hint){}}
        .onChange(of:history){_ in player?.stop()}
        .alert("确认删除本机记录？",isPresented:Binding(get:{removing != nil},set:{if !$0{removing=nil}}),presenting:removing){note in
            Button("删除",role:.destructive){perform("已删除。"){try FileManager.default.removeItem(at:store.path(note.id))}}
            Button("取消",role:.cancel){}
        }
    }
}
