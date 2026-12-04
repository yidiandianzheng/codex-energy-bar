import Foundation

@main
enum VideoHeatSourceTests {
    static func main() async throws {
        if CommandLine.arguments.contains("--live") {
            let snapshot = try await VideoHeatSnapshot.fetch()
            print("OpenRouter", snapshot.through, snapshot.entries.sorted { $0.value < $1.value })
            return
        }
        let rows: [[String: Any]] = (1...10).map { ["position": $0, "name": "Model \($0)"] }
        func page(_ items: [[String: Any]], through: String = "2026-11-30") throws -> String {
            let list: [String: Any] = ["@type": "ItemList", "@id": "https://openrouter.ai/rankings/video#leaderboard",
                                      "numberOfItems": 10, "itemListElement": items]
            let json = String(decoding: try JSONSerialization.data(withJSONObject: list), as: UTF8.self)
            return """
            <script type="application/ld+json">{"@type":"BreadcrumbList"}</script>
            <script type="application/ld+json">\(json)</script>
            Usage data through<!-- --> <time dateTime="\(through)T00:00:00.000Z">Nov 30</time>
            """
        }
        let snapshot = try VideoHeatSnapshot.parse(page(rows.reversed()))
        precondition(snapshot.through == "2026-11-30" && snapshot.entries["Model 10"] == 10)
        let copy = try JSONDecoder().decode(VideoHeatSnapshot.self, from: JSONEncoder().encode(snapshot))
        precondition(snapshot == copy)
        let invalidPages = try [
            page(Array(rows.dropLast())), page(rows, through: "2026-02-30"),
            page(rows.dropLast() + [rows[0]]),
            page(rows.dropLast() + [["position": 10, "name": "Model 1"]]),
            page(rows).replacingOccurrences(of: "#leaderboard", with: "#authors"),
            page(rows).replacingOccurrences(of: "Usage data through", with: "Retrieved on")
        ]
        for html in invalidPages { precondition((try? VideoHeatSnapshot.parse(html)) == nil) }
        print("VideoHeatSourceTests passed")
    }
}
