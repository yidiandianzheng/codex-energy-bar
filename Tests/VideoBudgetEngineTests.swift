import Foundation

@main
enum VideoBudgetEngineTests {
    static func main() {
        let now = ISO8601DateFormatter().date(from: "2026-12-01T01:00:00Z")!
        var platforms = VideoPlatformReading.loading
        for i in platforms.indices {
            platforms[i].state = .ok
            platforms[i].balance = VideoBalance(points: 1, memberPoints: nil, bonusPoints: nil)
        }
        let wan = VideoModelQuote(id: "wan-live", modelID: "wanx3.0", title: "Wan 3.0 720P",
                                  resolution: "720P", pointsPerSecond: 0.1)
        platforms[0].quotes = [wan]
        let official = VideoModelQuote(id: "wan-xyq", modelID: "wan3.0", title: "Wan 3.0 720P",
                                      resolution: "720p", pointsPerSecond: 0.2)
        platforms[1].quotes = [official]
        func entry(_ platform: String = "xinpianchang", _ model: String = "M",
                   _ rate: Double = 0.1, _ date: String = "2026-11-30",
                   _ basis: String = "second", _ duration: Int? = nil) -> VideoPriceEntry {
            VideoPriceEntry(platform: platform, model: model, resolution: "720p", basis: basis,
                            rate: rate, clipSeconds: duration, effectiveDate: date)
        }
        let source = [entry("libtv", "WAN 3.0", 999), entry("xiaoyunque", "wan3.0", 999),
                      entry("xinpianchang", "M", 99, "2026-11-01"),
                      entry(), entry("xinpianchang", "M", 100, "2026-12-02"),
                      entry("xinpianchang", "M", 100, "2026-11-31"),
                      entry("xinpianchang", "固定", 0.4, "2026-12-01", "clip", 1),
                      entry("xinpianchang", "八秒", 0.8, "2026-12-01", "clip", 8)]
        func rows(_ count: Int = 4, _ seconds: Int = 1,
                  _ imported: [VideoPriceEntry] = source) -> [VideoBudgetRow] {
            VideoBudgetEngine.rows(snapshot: VideoComputeSnapshot(platforms: platforms),
                                   imported: imported, count: count, seconds: seconds, resolution: "720P", now: now)
        }
        let all = rows()
        precondition(all.count == 5 && Set(all.map(\.id)).count == 5)
        let lib = all.first { $0.platform == "LibTV" }!
        precondition(lib.platformID == "libtv" && lib.unitRate == 0.1 && lib.billingBasis == "second")
        precondition(lib.source.contains("5 秒") && lib.unit == "积分" && lib.redoCount == 6)
        let xyq = all.first { $0.platform == "小云雀" }!
        precondition(xyq.perClip == 0.2 && xyq.redoCount == 1)
        let current = all.first { $0.model == "M" }!
        precondition(current.unit == "创作币" && current.perClip == 0.1 && current.source.contains("2026-11-30"))
        precondition(current.firstRound == 0.4 && current.remaining == 0.6 && current.redoCount == 6)
        let fixed = all.first { $0.model == "固定" }!
        precondition(fixed.firstRound == 1.6 && fixed.remaining == -0.6 && fixed.redoCount == 0)
        let mismatch = all.first { $0.model == "八秒" }!
        precondition(mismatch.billingBasis == "clip" && mismatch.unitRate == 0.8 && mismatch.clipSeconds == 8)
        precondition(mismatch.perClip == nil && mismatch.redoCount == nil && mismatch.note!.contains("8 秒"))

        platforms[0].state = .stale("旧")
        platforms[1].state = .failed("失败")
        platforms[2].balance?.expiresAt = now
        let uncertain = rows()
        precondition(uncertain.allSatisfy { $0.remaining == nil && $0.redoCount == nil })
        for title in ["LibTV", "小云雀"] {
            let estimates = uncertain.filter { $0.platform == title }
            precondition(estimates.count == 2 && estimates[0].source.contains("当前未核实"))
            precondition(estimates[0].perClip == nil && estimates[0].firstRound == nil)
            precondition(estimates[1].source.contains("导入") && estimates[1].perClip == 999)
        }
        platforms[2].balance?.expiresAt = nil
        platforms[2].balance?.points = 0
        precondition(rows().first { $0.model == "M" }!.remaining == -0.4)
        platforms[2].balance?.points = 1
        precondition(rows(10).first { $0.model == "M" }!.redoCount == 0)
        precondition(rows(1, 1, [entry("xinpianchang", "tiny", 1e-50)]).last!.redoCount == nil)
        precondition(rows(1, 1, [entry("xinpianchang", "huge", .infinity)]).last!.perClip == nil)
        precondition(rows(0).allSatisfy { $0.firstRound == nil })
        precondition(rows(1, 0).allSatisfy { $0.perClip == nil })
        precondition(rows(1, 1, []).last?.model == "暂无报价")
        let standard = entry()
        precondition(standard.id == entry("Xinpianchang", " m ", 50).id)
        precondition(standard.id != entry("xinpianchang", "M", 0.1, "2026-12-01").id)
        precondition(entry("a:b", "c").id != entry("a", "b:c").id)
        platforms[0].state = .ok
        platforms[0].quotes = [VideoModelQuote(id: "seedance", modelID: "star-video2.5-draft",
            title: "Seedance 2.5 720P", resolution: "720P", pointsPerSecond: 0.2)]
        let tiers = rows(1, 1, [entry("libtv", "Seedance 2.5"), entry("libtv", "Seedance 2.5 Draft")])
            .filter { $0.platform == "LibTV" }
        precondition(tiers.count == 2 && tiers[0].model.contains("Draft") && tiers[1].model == "Seedance 2.5")
        var higher = entry("libtv", "Seedance 2.5 Draft", 0.3)
        higher.resolution = "1080p"
        platforms[0].quotes[0].quotedAt = now
        let catalog = VideoBudgetEngine.rows(snapshot: VideoComputeSnapshot(platforms: platforms),
                                            imported: [higher], count: 2, seconds: 5, resolution: "all", now: now)
        let specs = catalog.filter { $0.platformID == "libtv" }
        precondition(specs.count == 2 && Set(specs.map { $0.resolution.lowercased() }) == ["720p", "1080p"])
        precondition(specs.first { $0.quotedAt == now }?.unitRate == 0.2)
        platforms[0].state = .failed("余额读取失败")
        let quoteOnly = rows(1, 1, []).first { $0.platformID == "libtv" }!
        precondition(quoteOnly.firstRound == 0.2 && quoteOnly.remaining == nil && quoteOnly.redoCount == nil)
        platforms[0].state = .stale("旧")
        let historic = rows(1, 1, []).first { $0.platformID == "libtv" }!
        precondition(historic.firstRound == nil && historic.unitRate == 0.2 && historic.source.contains("旧报价"))
        print("视频模型预算回归通过")
    }
}
