import Foundation

@main
enum VideoBudgetConversionTests {
    static func main() throws {
        let lib = VideoCreditConversion(paidCNY: 39, receivedCredits: 1000)
        let xyq = VideoCreditConversion(paidCNY: 2, receivedCredits: 5)
        precondition(lib.yuan(for: 1000) == 39 && lib.yuan(for: 0.01)! > 0)
        precondition(xyq.yuan(for: 5) == 2 && xyq.yuan(for: 0) == 0)
        for invalid: Double? in [nil, -.infinity, .infinity, .nan, -1] {
            precondition(lib.yuan(for: invalid) == nil)
        }
        for invalid in [0.0, -1, .infinity, .nan] {
            precondition(VideoCreditConversion(paidCNY: invalid, receivedCredits: 1).yuan(for: 1) == nil)
            precondition(VideoCreditConversion(paidCNY: 1, receivedCredits: invalid).yuan(for: 1) == nil)
        }
        let large = VideoCreditConversion(paidCNY: 1e300, receivedCredits: 1e200)
        precondition(large.yuan(for: 1e300) == nil && large.yuan(for: 1e100)!.isFinite)
        let small = VideoCreditConversion(paidCNY: 1e-300, receivedCredits: 1e200)
        precondition(small.yuan(for: 1) == nil && small.yuan(for: 1e300)! > 0)
        // Published custom top-up reference: 16 eight-second clips at 8 points/s.
        var live = VideoPlatformReading.loading[0]
        live.state = .ok
        live.quotes = [VideoModelQuote(id: "example", modelID: "example", title: "示例模型",
                                       resolution: "720P", pointsPerSecond: 8)]
        let quote = VideoBudgetEngine.rows(snapshot: VideoComputeSnapshot(platforms: [live]), imported: [],
                                           count: 16, seconds: 8, resolution: "720p")[0]
        let official = VideoPlatformReferencePrice.forPlatform(quote.platformID)!
        precondition(official.ratio.paidCNY == 4800 && official.ratio.receivedCredits == 72000)
        precondition(quote.perClip == 64 && quote.firstRound == 1024)
        precondition((official.ratio.yuan(for: quote.perClip)! * 100).rounded() == 427)
        precondition((official.ratio.yuan(for: quote.firstRound)! * 100).rounded() == 6827)
        let annual = LibTVAnnualPlan.matching("至尊版VIP")!
        precondition(annual.id == "supreme-50500" && annual.ratio.receivedCredits == 636_000)
        precondition(LibTVAnnualPlan.standard.ratio.receivedCredits == 18_000)
        precondition(LibTVAnnualPlan.all.first { $0.id == "supreme-66000" }?.ratio.receivedCredits == 837_000)
        precondition(LibTVAnnualPlan.all.first { $0.id == "supreme-92000" }?.ratio.receivedCredits == 1_305_000)
        precondition(LibTVAnnualPlan.all.first { $0.id == "supreme-50500-renew" }?.ratio.receivedCredits == 606_000)
        precondition(LibTVAnnualPlan.matching("未识别") == nil)
        precondition((annual.ratio.yuan(for: 64)! * 100).rounded() == 104)
        precondition((annual.ratio.yuan(for: 768)! * 100).rounded() == 1244)
        for id in ["xiaoyunque", "xinpianchang"] {
            let reference = VideoPlatformReferencePrice.forPlatform(id)!
            precondition(reference.label.contains("会员") && reference.sourceURL.scheme == "https")
        }
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = directory.appendingPathComponent("ratios.json")
        let before = try VideoCreditConversionStore.load(from: file)
        precondition(before.isEmpty)
        let initial = ["libtv": lib]
        try VideoCreditConversionStore.save(initial, to: file, replacing: before)
        var updated = initial
        updated["xiaoyunque"] = xyq
        try VideoCreditConversionStore.save(updated, to: file, replacing: initial)
        func expectError(_ action: () throws -> Void) {
            do { try action(); preconditionFailure("应拒绝此操作") } catch {}
        }
        expectError { try VideoCreditConversionStore.save(initial, to: file, replacing: initial) }
        expectError { try VideoCreditConversionStore.save(initial, to: file) }
        expectError { try VideoCreditConversionStore.save(["invalid": lib], to: file) }
        let saved = try VideoCreditConversionStore.load(from: file)
        precondition(saved == updated)
        let corrupt = Data("broken".utf8)
        try corrupt.write(to: file)
        expectError { try VideoCreditConversionStore.save(initial, to: file) }
        let preserved = try Data(contentsOf: file)
        precondition(preserved == corrupt)
        print("分平台人民币换算、异常数值、本机保存及并发冲突检查通过")
    }
}
