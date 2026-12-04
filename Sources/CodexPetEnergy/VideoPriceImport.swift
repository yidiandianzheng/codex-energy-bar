import Foundation
import Darwin

struct VideoPricePreview {
    let added: Int
    let changed: Int
    let unchanged: Int
    let errors: [String]
    let merged: [VideoPriceEntry]
    let changes: [String]
}

enum VideoPriceImport {
    static let template = """
    平台,模型,分辨率,计费方式,单价,适用秒数,生效日期
    小云雀,示例模型A,720p,每秒,2.5,,2026-12-01
    新片场,示例模型B,1080p,每条,40,5,2026-12-01
    """
    static let maximumInputBytes = 1_048_576
    private static let maxEntries = 5_000
    private static let maxArchiveBytes = 8 * maximumInputBytes
    private static let header = ["平台", "模型", "分辨率", "计费方式", "单价", "适用秒数", "生效日期"]

    private struct Problem: LocalizedError {
        let errorDescription: String?
        init(_ message: String) { errorDescription = message }
    }

    private struct Archive: Codable {
        let version: Int
        let entries: [VideoPriceEntry]
    }

    private struct Row {
        let line: Int
        let fields: [String]
    }

    static func preview(_ text: String, existing: [VideoPriceEntry]) -> VideoPricePreview {
        func failed(_ errors: [String]) -> VideoPricePreview {
            VideoPricePreview(added: 0, changed: 0, unchanged: 0, errors: errors, merged: existing, changes: [])
        }
        do {
            try validate(existing)
            let rows = try parse(text)
            guard let first = rows.first, Set(first.fields) == Set(header), first.fields.count == header.count else {
                throw Problem("首行须包含七个表头：" + header.joined(separator: "、"))
            }
            guard rows.count > 1 else { throw Problem("表头下方至少需要一行价格。") }
            let columns = try header.map { name -> Int in
                guard let index = first.fields.firstIndex(of: name) else { throw Problem("缺少表头" + name) }
                return index
            }
            var merged = existing
            var indices = Dictionary(uniqueKeysWithValues: existing.enumerated().map { ($1.id, $0) })
            var seen: [VideoPriceEntry.ID: (rate: Double, line: Int)] = [:]
            var errors = [String](), changes = [String]()
            var added = 0, changed = 0, unchanged = 0
            for row in rows.dropFirst() {
                do {
                    guard row.fields.count == header.count else { throw Problem("应有 7 列，实际有 \(row.fields.count) 列。") }
                    let entry = try makeEntry(columns.map { row.fields[$0] })
                    if let first = seen[entry.id] {
                        guard first.rate == entry.rate else { throw Problem("与第 \(first.line) 行规格和日期相同，单价冲突。") }
                        unchanged += 1
                        continue
                    }
                    seen[entry.id] = (entry.rate, row.line)
                    let currency = entry.platform == "xinpianchang" ? "创作币" : "积分"
                    let platform = ["libtv": "LibTV", "xiaoyunque": "小云雀", "xinpianchang": "新片场"][entry.platform] ?? entry.platform
                    let unit = entry.basis == "second" ? currency + "/秒" : currency + "/条（\(entry.clipSeconds ?? 0)秒）"
                    let label = "第 \(row.line) 行 · \(platform) · \(entry.model) · \(entry.resolution) · \(entry.effectiveDate)"
                    if let position = indices[entry.id] {
                        let previous = merged[position]
                        if previous.rate == entry.rate {
                            unchanged += 1
                        } else {
                            changed += 1
                            merged[position] = entry
                            changes.append("\(label) · 改价 \(previous.rate) → \(entry.rate)\(unit)")
                        }
                    } else {
                        indices[entry.id] = merged.count
                        merged.append(entry)
                        added += 1
                        changes.append("\(label) · 新增 \(entry.rate)\(unit)")
                    }
                } catch {
                    errors.append("第 \(row.line) 行 · " + error.localizedDescription)
                }
            }
            if merged.count > maxEntries { errors.append("合并后的价目表最多支持 \(maxEntries) 条。") }
            guard errors.isEmpty else { return failed(errors) }
            return VideoPricePreview(added: added, changed: changed, unchanged: unchanged,
                                     errors: [], merged: merged, changes: changes)
        } catch {
            return failed([error.localizedDescription])
        }
    }

    private static func parse(_ text: String) throws -> [Row] {
        guard text.utf8.count <= maximumInputBytes else { throw Problem("价格表超过 1 MiB。") }
        var source = text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        if source.first == "\u{feff}" { source.removeFirst() }
        let delimiter: Character = source.prefix(while: { $0 != "\n" }).contains("\t") ? "\t" : ","
        var rows = [Row](), fields = [String](), field = ""
        var quoted = false, closed = false, line = 1
        func finishField() throws {
            guard fields.count < header.count else { throw Problem("第 \(line) 行超过 7 列。") }
            fields.append(field.trimmingCharacters(in: .whitespacesAndNewlines))
            field = ""
            closed = false
        }
        func finishRow() throws {
            try finishField()
            if fields.count > 1 || fields.first != "" {
                guard rows.count <= maxEntries else { throw Problem("每批最多支持 \(maxEntries) 行价格。") }
                rows.append(Row(line: line, fields: fields))
            }
            fields = []
            line += 1
        }
        for char in source {
            if quoted {
                if char == "\"" { quoted = false; closed = true }
                else if char == "\n" { throw Problem("第 \(line) 行含换行字段，请将每个价格放在一行。") }
                else { field.append(char) }
            } else if char == delimiter {
                try finishField()
            } else if char == "\n" {
                try finishRow()
            } else if char == "\"" {
                if closed { field.append(char) }
                else if !field.isEmpty { throw Problem("第 \(line) 行引号位置无效。") }
                quoted = true
                closed = false
            } else if closed {
                throw Problem("第 \(line) 行结束引号后含多余字符。")
            } else {
                field.append(char)
            }
        }
        guard !quoted else { throw Problem("第 \(line) 行引号未闭合。") }
        try finishRow()
        return rows
    }

    private static func makeEntry(_ values: [String]) throws -> VideoPriceEntry {
        let platform: String
        switch values[0].lowercased() {
        case "libtv": platform = "libtv"
        case "小云雀", "xiaoyunque": platform = "xiaoyunque"
        case "新片场", "xinpianchang": platform = "xinpianchang"
        default: throw Problem("平台须为 LibTV、小云雀或新片场。")
        }
        let basis: String
        switch values[3].lowercased() {
        case "每秒", "按秒", "second": basis = "second"
        case "每条", "按条", "clip": basis = "clip"
        default: throw Problem("计费方式须为每秒或每条。")
        }
        guard let rate = Double(values[4]) else { throw Problem("单价格式无效。") }
        let seconds = Int(values[5])
        if !values[5].isEmpty && seconds == nil { throw Problem("适用秒数须为整数。") }
        let entry = VideoPriceEntry(platform: platform, model: values[1], resolution: values[2],
                                    basis: basis, rate: rate, clipSeconds: seconds, effectiveDate: values[6])
        try validate(entry)
        return entry
    }

    private static func validate(_ entry: VideoPriceEntry) throws {
        guard ["libtv", "xiaoyunque", "xinpianchang"].contains(entry.platform) else { throw Problem("平台无效。") }
        for name in [entry.model, entry.resolution] {
            guard !name.isEmpty, name.utf8.count <= 256,
                  name == name.trimmingCharacters(in: .whitespacesAndNewlines),
                  name.rangeOfCharacter(from: .controlCharacters) == nil else {
                throw Problem("模型和分辨率必须填写，且须为 256 字节以内的单行文字。")
            }
        }
        guard entry.rate.isFinite, entry.rate > 0 else { throw Problem("单价须为大于零的有限数值。") }
        switch entry.basis {
        case "clip" where (entry.clipSeconds ?? 0) > 0: break
        case "second" where entry.clipSeconds == nil: break
        default: throw Problem("每条计费须填写正整数适用秒数，每秒计费请留空。")
        }
        let date = entry.effectiveDate
        let parts = date.split(separator: "-", omittingEmptySubsequences: false)
        guard date.utf8.count == 10, parts.map(\.count) == [4, 2, 2],
              parts.allSatisfy({ $0.utf8.allSatisfy { (48...57).contains($0) } }),
              let y = Int(parts[0]), y >= 1, let m = Int(parts[1]), (1...12).contains(m), let d = Int(parts[2]) else {
            throw Problem("生效日期须为 yyyy-MM-dd。")
        }
        let leap = y.isMultiple(of: 4) && (!y.isMultiple(of: 100) || y.isMultiple(of: 400))
        let days = [31, leap ? 29 : 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31]
        guard (1...days[m - 1]).contains(d) else { throw Problem("生效日期不存在。") }
    }

    private static func validate(_ entries: [VideoPriceEntry]) throws {
        guard entries.count <= maxEntries else { throw Problem("本机价格条数超出上限。") }
        var ids = Set<VideoPriceEntry.ID>()
        for entry in entries {
            try validate(entry)
            guard ids.insert(entry.id).inserted else { throw Problem("本机价格表含重复规格与日期。") }
        }
    }

    private static func location() throws -> URL {
        try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: false)
            .appendingPathComponent("CodexPetEnergy/video-prices.json")
    }

    static func load() throws -> [VideoPriceEntry] { try load(from: location()) }

    static func load(from file: URL) throws -> [VideoPriceEntry] {
        let handle: FileHandle
        do { handle = try FileHandle(forReadingFrom: file) }
        catch let error as NSError where error.domain == NSCocoaErrorDomain && [NSFileNoSuchFileError, NSFileReadNoSuchFileError].contains(error.code) { return [] }
        defer { try? handle.close() }
        let data = try handle.read(upToCount: maxArchiveBytes + 1) ?? Data()
        guard data.count <= maxArchiveBytes else { throw Problem("本机价格文件过大。") }
        let archive = try JSONDecoder().decode(Archive.self, from: data)
        guard archive.version == 1 else { throw Problem("本机价格文件版本不兼容。") }
        try validate(archive.entries)
        return archive.entries
    }

    static func save(_ entries: [VideoPriceEntry]) throws {
        try save(entries, to: location())
    }

    static func save(_ entries: [VideoPriceEntry], replacing expected: [VideoPriceEntry]) throws {
        try save(entries, to: location(), replacing: expected)
    }

    static func save(_ entries: [VideoPriceEntry], to file: URL, replacing expected: [VideoPriceEntry]? = nil) throws {
        try validate(entries)
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        let lock = open(file.appendingPathExtension("lock").path, O_CREAT | O_RDWR, S_IRUSR | S_IWUSR)
        guard lock >= 0 else { throw Problem("无法打开本机价格文件的写入锁。") }
        defer { close(lock) }
        guard flock(lock, LOCK_EX | LOCK_NB) == 0 else { throw Problem("价格表正在写入，请重新预览。") }
        let stored = try load(from: file)
        if let expected, stored != expected { throw Problem("本机价格表已更新，请重新预览。") }
        let bytes = try JSONEncoder().encode(Archive(version: 1, entries: entries))
        guard bytes.count <= maxArchiveBytes else { throw Problem("保存后的价格表超过文件上限。") }
        try bytes.write(to: file, options: .atomic)
    }
}
