import Foundation

@main
enum VideoCostComparisonTests {
    static func main() {
        func row(_ id: String, platform: String = "libtv", model: String = "Seedance 2.5 正式",
                 resolution: String = "720P", credits: Double? = 1.2, batch: Double? = 3.6) -> VideoBudgetRow {
            VideoBudgetRow(id: id, platform: platform, platformID: platform, unitRate: nil,
                           billingBasis: "second", quotedAt: nil, clipSeconds: nil, model: model,
                           resolution: resolution, unit: platform == "xinpianchang" ? "创作币" : "积分",
                           source: "测试报价", currentBalance: nil, perClip: credits, firstRound: batch,
                           remaining: nil, redoCount: nil, note: nil)
        }
        let baseline = row("a")
        let other = row("b", platform: "xinpianchang", model: "Seedance 2.5 720p",
                        resolution: "720p", credits: 4.8, batch: 14.4)
        let draft = row("c", model: "Seedance 2.5 样片")
        let differentResolution = row("d", resolution: "1080P")
        let unavailable = row("e", credits: nil, batch: nil)
        let missing = row("missing:libtv", model: "暂无报价", credits: nil, batch: nil)
        let incompleteBatch = row("f", batch: nil)
        let additionalOffer = row("g", platform: "xinpianchang")
        let rows = [baseline, other, draft, differentResolution, missing, unavailable, other, incompleteBatch, additionalOffer]
        precondition(VideoCostComparison.offers(for: baseline, in: rows).map(\.id) == ["a", "b", "f", "g"])
        precondition(VideoCostComparison.offers(for: draft, in: rows).map(\.id) == ["c"])
        precondition(VideoCostComparison.offers(for: missing, in: rows).isEmpty)

        let libRatio = VideoCreditConversion(paidCNY: 1, receivedCredits: 1000)
        let xpcRatio = VideoCreditConversion(paidCNY: 2, receivedCredits: 1000)
        let baseCost = VideoCostComparison.cost(for: baseline, using: libRatio)
        let otherCost = VideoCostComparison.cost(for: other, using: xpcRatio)
        func near(_ actual: Double?, _ expected: Double) -> Bool {
            actual.map { abs($0 - expected) < 1e-12 } == true
        }
        precondition(near(baseCost.perClip, 0.0012) && near(baseCost.batch, 0.0036))
        precondition(near(otherCost.perClip, 0.0096) && near(otherCost.batch, 0.0288))
        let difference = otherCost.difference(from: baseCost)
        precondition(near(difference.perClip, 0.0084) && near(difference.batch, 0.0252))
        precondition(near(baseCost.difference(from: otherCost).batch, -0.0252))
        let partial = VideoCostComparison.cost(for: incompleteBatch, using: libRatio).difference(from: baseCost)
        precondition(partial.perClip == 0 && partial.batch == nil)
        for unknown in [VideoCostComparison.cost(for: baseline, using: nil),
                        VideoCostComparison.cost(for: missing, using: libRatio)] {
            precondition(unknown.perClip == nil && unknown.batch == nil)
            let unknownDiff = baseCost.difference(from: unknown)
            precondition(unknownDiff.perClip == nil && unknownDiff.batch == nil)
        }
        print("跨平台同规格报价、人民币金额与差额验证通过")
    }
}
