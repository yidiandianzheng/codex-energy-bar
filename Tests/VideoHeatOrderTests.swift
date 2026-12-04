import Foundation

@main
enum VideoHeatOrderTests {
    static func main() {
        func row(_ id: String, _ model: String, _ res: String, _ platform: String = "libtv") -> VideoBudgetRow {
            VideoBudgetRow(id: id, platform: platform, platformID: platform, unitRate: nil, billingBasis: "second",
                           quotedAt: nil, clipSeconds: nil, model: model, resolution: res, unit: "积分", source: "",
                           currentBalance: nil, perClip: nil, firstRound: nil, remaining: nil, redoCount: nil, note: nil)
        }
        let ranks = VideoHeatOrder(ranks: ["ByteDance: Seedance 2.5": 2, "Alibaba: Wan 3.0": 1,
                                          "ByteDance: Seedance 2.5 Draft": 5, "Seedance 2.0 Flash": 9])
        let seed = row("s", "Seedance 2.5 1080P", "1080p")
        let standard = row("standard", "SEEDANCE 2.5 正式 720P", "720p", "xiaoyunque")
        let sample = row("sample", "Seedance 2.5 样片 480P（Draft）", "480P")
        let draft = row("draft", "Seedance 2.5 Draft 480P", "480p", "xiaoyunque")
        let wan = row("wan", "WAN 3.0 4K", "4k")
        let prime = row("prime", "Wan 3.0 Prime", "720p")
        let flash = row("flash", "Seedance 2.5 Flash", "720p")
        let other = row("other", "Seedance 2.50", "720p")
        let missing = row("missing:libtv:all", "暂无报价", "—")
        let missing2 = row("missing:xiaoyunque:all", "暂无报价", "—", "xiaoyunque")
        precondition(ranks.rank(for: seed) == 2 && ranks.rank(for: standard) == 2)
        precondition(ranks.rank(for: draft) == 5 && ranks.rank(for: sample) == 5)
        precondition([prime, flash, other, missing].allSatisfy { ranks.rank(for: $0) == nil })
        precondition(ranks.modelKey(for: missing) != ranks.modelKey(for: missing2))
        let rows = [prime, flash, seed, wan, sample, missing, draft, other, standard]
        let expected = ["wan", "standard", "s", "sample", "draft", "other", "flash", "prime", "missing:libtv:all"]
        precondition(ranks.sorted(rows).map(\.id) == expected)
        precondition(ranks.sorted(rows.reversed()).map(\.id) == expected)
        let filtered = rows.filter { $0.platformID == "libtv" }
        precondition(ranks.sorted(filtered).map(\.id) == expected.filter { !["standard", "draft"].contains($0) })
        let unranked = VideoHeatOrder(ranks: [:])
        precondition(unranked.sorted(rows).last?.id == missing.id)
        print("视频模型热度排序回归通过")
    }
}
