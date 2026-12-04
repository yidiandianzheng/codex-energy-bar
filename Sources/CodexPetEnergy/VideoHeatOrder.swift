import Foundation

/// Matches model editions first, then keeps all comparable resolution/platform quotes together.
struct VideoHeatOrder {
    private let ranksByModel: [String: Int]

    init(ranks: [String: Int]) {
        var indexed: [String: Int] = [:]
        for (title, rank) in ranks where rank > 0 {
            let key = Self.key(title)
            guard !key.isEmpty else { continue }
            indexed[key] = min(indexed[key] ?? rank, rank)
        }
        ranksByModel = indexed
    }

    func modelKey(for row: VideoBudgetRow) -> String {
        if row.id.hasPrefix("missing:") || row.model == "暂无报价" {
            return "missing:" + row.platformID
        }
        return Self.key(row.model, resolution: row.resolution)
    }

    func rank(for row: VideoBudgetRow) -> Int? {
        ranksByModel[modelKey(for: row)]
    }

    func sorted(_ rows: [VideoBudgetRow]) -> [VideoBudgetRow] {
        let keyed = rows.map { row in
            let model = modelKey(for: row)
            let rank = ranksByModel[model]
            let section = model.hasPrefix("missing:") ? 2 : (rank == nil ? 1 : 0)
            let resolution = row.resolution.lowercased()
            return (row, (section, rank ?? Int.max, model, Self.height(resolution), resolution, row.platformID), row.id)
        }
        return keyed.sorted { a, b in
            a.1 == b.1 ? a.2 < b.2 : a.1 < b.1
        }.map { $0.0 }
    }

    private static func height(_ resolution: String) -> Int {
        if resolution.hasSuffix("p") { return Int(resolution.dropLast()) ?? Int.max }
        switch resolution {
        case "2k": return 1440
        case "4k": return 2160
        case "8k": return 4320
        default: return Int.max
        }
    }

    private static func key(_ title: String, resolution: String = "") -> String {
        var text = title.precomposedStringWithCompatibilityMapping.lowercased()
        // OpenRouter display names may include a publisher followed by a colon.
        if let colon = text.firstIndex(of: ":") { text = String(text[text.index(after: colon)...]) }
        let tokens = text.components(separatedBy: CharacterSet.alphanumerics
            .union(CharacterSet(charactersIn: ".")).inverted).filter { !$0.isEmpty }
        let spec = resolution.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let name = tokens.filter { $0 != spec }.joined()
        switch name {
        case "seedance2.5正式": return "seedance2.5"
        case "seedance2.5样片", "seedance2.5样片draft": return "seedance2.5draft"
        default: return name
        }
    }
}
