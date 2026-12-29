import Foundation
import SQLite3

struct BreakSource: Codable, Equatable {
    let publisher: String
    let title: String
    let url: URL

    var usable: Bool {
        url.scheme == "https" && url.host != nil && url.user == nil && url.password == nil &&
            !publisher.isEmpty && !title.isEmpty
    }
}

struct BreakTip: Codable, Identifiable, Equatable {
    let id: String
    let topic: String
    let surprising: Bool
    let title: String
    let detail: String
    let explanation: String
    let reviewed: String
    let sources: [BreakSource]

    var usable: Bool {
        !id.isEmpty && !topic.isEmpty && !explanation.isEmpty &&
        (1...22).contains(title.count) && (1...42).contains(detail.count) &&
        detail.contains(where: { $0.isNumber }) && !(title + detail).contains(where: { $0.isNewline }) &&
        (1...2).contains(sources.count) && sources.allSatisfy(\.usable) &&
        ISO8601DateFormatter().date(from: reviewed + "T00:00:00Z") != nil
    }

    func matches(_ query: String) -> Bool {
        let text = ([title, detail, explanation, topic, surprising ? "反常识" : ""] +
                    sources.map(\.publisher)).joined(separator: " ")
        return query.split(whereSeparator: { $0.isWhitespace }).allSatisfy {
            text.localizedCaseInsensitiveContains(String($0))
        }
    }

    // 程序单独调试或资源缺失时仍可退出休息，不用虚构数据替代来源。
    static let fallback = BreakTip(id: "rest", topic: "休息", surprising: false,
        title: "松松肩，看看远处。", detail: "离开屏幕，休息一会儿。",
        explanation: "暂时无法加载知识库。", reviewed: "", sources: [])
}

enum BreakKnowledge {
    static let bundled: [BreakTip] = {
        let path = Bundle.main.url(forResource: "BreakKnowledge", withExtension: "sqlite")
            ?? Bundle.main.executableURL?.deletingLastPathComponent().appendingPathComponent("BreakKnowledge.sqlite")
        guard let path else { return [] }
        return readDatabase(path)
    }()

    static func readDatabase(_ url: URL) -> [BreakTip] {
        var db: OpaquePointer?
        defer { if let db { sqlite3_close(db) } }
        guard sqlite3_open_v2(url.path, &db, SQLITE_OPEN_READONLY, nil) == SQLITE_OK else { return [] }
        let query = """
        SELECT l.id,l.topic,l.surprising,l.question,l.answer,l.explanation,l.reviewed,
               r.publisher,r.title,r.url,s.publisher,s.title,s.url
          FROM lessons l JOIN refs r ON r.id=l.ref LEFT JOIN refs s ON s.id=l.related
          ORDER BY l.rowid
        """
        var cursor: OpaquePointer?
        guard sqlite3_prepare_v2(db, query, -1, &cursor, nil) == SQLITE_OK else { return [] }
        defer { sqlite3_finalize(cursor) }
        func field(_ index: Int32) -> String {
            guard let value = sqlite3_column_text(cursor, index) else { return "" }
            return String(cString: value)
        }
        var result: [BreakTip] = []
        while sqlite3_step(cursor) == SQLITE_ROW {
            let refs = [Int32(7), 10].compactMap { i -> BreakSource? in
                guard !field(i).isEmpty, let url = URL(string: field(i+2)) else { return nil }
                return BreakSource(publisher: field(i), title: field(i+1), url: url)
            }
            let tip = BreakTip(id: field(0), topic: field(1), surprising: field(2) == "1",
                               title: field(3), detail: field(4), explanation: field(5),
                               reviewed: field(6), sources: refs)
            if tip.usable { result.append(tip) }
        }
        return result
    }

    /// 本地可选增补文件仅含资料，不执行 SQL。每次新开休息或知识库时读取，不能覆盖随包条目。
    static var supplement: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("CodexPetEnergy/BreakKnowledge.json")
    }

    static func load(extra: URL = supplement) -> [BreakTip] {
        var result = bundled
        guard let size = try? extra.resourceValues(forKeys: [.fileSizeKey]).fileSize,
              size <= 2_000_000, let data = try? Data(contentsOf: extra),
              let records = try? JSONDecoder().decode([BreakTip].self, from: data) else { return result }
        var keys = Set(result.map(\.id))
        var titles = Set(result.map(\.title))
        for item in records where item.usable && !keys.contains(item.id) && !titles.contains(item.title) {
            keys.insert(item.id)
            titles.insert(item.title)
            result.append(item)
        }
        return result
    }
}

/// 正式轮次仅保存题号和已看集合。预览用独立的内存实例，不改变学习进度。
final class BreakDeck {
    private struct History: Codable {
        var round: Int?
        var current: String?
        var seen = Set<String>()
    }
    private let key = "energy-rest-knowledge-v1"
    private let defaults: UserDefaults?
    private var history = History()

    init(defaults: UserDefaults? = nil) {
        self.defaults = defaults
        if let data = defaults?.data(forKey: key),
           let saved = try? JSONDecoder().decode(History.self, from: data) { history = saved }
    }

    func pick(from items: [BreakTip], round: Int, next: Bool = false) -> BreakTip {
        guard let first = items.first else { return .fallback }
        let last = items.first { $0.id == history.current }
        if !next, history.round == round, let last { return last }
        var pool = items.filter { !history.seen.contains($0.id) }
        if pool.isEmpty {
            history.seen.removeAll()
            pool = items
        }
        if let last, pool.count > 1 {
            pool.removeAll { $0.id == last.id }
            let topics = pool.filter { $0.topic != last.topic }
            if !topics.isEmpty { pool = topics }
            let alternate = pool.filter { $0.surprising != last.surprising }
            if !alternate.isEmpty { pool = alternate }
        }
        let chosen = history.current == nil ? first : (pool.randomElement() ?? first)
        history.current = chosen.id
        history.round = round
        history.seen.insert(chosen.id)
        if let defaults, let data = try? JSONEncoder().encode(history) { defaults.set(data, forKey: key) }
        return chosen
    }
}
