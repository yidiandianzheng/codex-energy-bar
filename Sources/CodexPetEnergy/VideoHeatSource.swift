import Foundation

/// Official weekly request ranks published by OpenRouter (CC BY 4.0).
struct VideoHeatSnapshot: Codable, Equatable {
    let through: String
    let entries: [String: Int]

    static let sourceURL = URL(string: "https://openrouter.ai/rankings/video")!

    static func fetch() async throws -> VideoHeatSnapshot {
        var request = URLRequest(url: sourceURL, timeoutInterval: 20)
        request.setValue("text/html", forHTTPHeaderField: "Accept")
        request.setValue("en-US", forHTTPHeaderField: "Accept-Language")
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200,
              let html = String(data: data, encoding: .utf8) else {
            throw URLError(.badServerResponse)
        }
        return try parse(html)
    }

    private struct Leaderboard: Decodable {
        struct Row: Decodable { let name: String; let position: Int }
        let numberOfItems: Int
        let itemListElement: [Row]
    }

    static func parse(_ html: String) throws -> VideoHeatSnapshot {
        let source = html as NSString
        let fullRange = NSRange(location: 0, length: source.length)
        // Use the displayed data-through date, which can precede the retrieval date.
        let datePattern = #"Usage data through(?:\s|<!--.*?-->)*<time\b[^>]*\bdatetime=["'](\d{4}-\d{2}-\d{2})(?:T[^"']*)?["']"#
        let dateRegex = try NSRegularExpression(pattern: datePattern, options: [.caseInsensitive])
        guard let dateMatch = dateRegex.firstMatch(in: html, range: fullRange) else {
            throw URLError(.cannotParseResponse)
        }
        let through = source.substring(with: dateMatch.range(at: 1))
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "yyyy-MM-dd"
        formatter.isLenient = false
        guard let date = formatter.date(from: through), formatter.string(from: date) == through else {
            throw URLError(.cannotParseResponse)
        }

        let scriptPattern = #"<script\b[^>]*\btype\s*=\s*["']application/ld\+json["'][^>]*>(.*?)</script\s*>"#
        let scripts = try NSRegularExpression(pattern: scriptPattern, options: [.caseInsensitive, .dotMatchesLineSeparators])
        for match in scripts.matches(in: html, range: fullRange) {
            let data = Data(source.substring(with: match.range(at: 1)).utf8)
            guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  object["@id"] as? String == sourceURL.absoluteString + "#leaderboard",
                  object["@type"] as? String == "ItemList" else { continue }
            let list = try JSONDecoder().decode(Leaderboard.self, from: data)
            let rows = list.itemListElement
            guard list.numberOfItems >= 10, list.numberOfItems == rows.count,
                  Set(rows.map(\.position)) == Set(1...rows.count),
                  Set(rows.map(\.name)).count == rows.count,
                  rows.allSatisfy({ !$0.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) else {
                throw URLError(.cannotParseResponse)
            }
            return VideoHeatSnapshot(through: through, entries: Dictionary(uniqueKeysWithValues: rows.map { ($0.name, $0.position) }))
        }
        throw URLError(.cannotParseResponse)
    }
}
