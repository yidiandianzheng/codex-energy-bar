import Foundation

// 同一份 Excel 粘贴数据从预览走到预算，检查三个模型对同一批视频的结果。
@main
struct VideoBudgetWorkflowTests {
    static func main() {
        let tsv = [
            ["平台", "模型", "分辨率", "计费方式", "单价", "适用秒数", "生效日期"],
            ["LibTV", "快速演示", "720p", "每秒", "10", "", "2026-01-01"],
            ["LibTV", "高画质演示", "720p", "每秒", "15", "", "2026-01-01"],
            ["新片场", "标准演示", "720p", "每条", "50", "8", "2026-01-01"]
        ].map { $0.joined(separator: "\t") }.joined(separator: "\r\n")

        let preview = VideoPriceImport.preview(tsv, existing: [])
        precondition(preview.errors.isEmpty && preview.added == 3, "\(preview.errors)")
        var platforms = VideoPlatformReading.loading
        for index in platforms.indices where platforms[index].kind != .xiaoyunque {
            platforms[index].state = .ok
            platforms[index].balance = VideoBalance(points: platforms[index].kind == .libtv ? 1600 : 800)
        }
        let snapshot = VideoComputeSnapshot(platforms: platforms)
        let rows = VideoBudgetEngine.rows(snapshot: snapshot, imported: preview.merged,
                                          count: 12, seconds: 8, resolution: "720p")
        let expected: [(String, Double, Double, Int)] = [
            ("快速演示", 80, 960, 8), ("高画质演示", 120, 1440, 1), ("标准演示", 50, 600, 4)
        ]
        for (name, single, total, retries) in expected {
            let row = rows.first { $0.model == name }
            precondition(row?.perClip == single && row?.firstRound == total && row?.redoCount == retries, name)
        }
        let repeated = VideoPriceImport.preview(tsv, existing: preview.merged)
        precondition(repeated.added == 0 && repeated.changed == 0 && repeated.unchanged == 3)
        print("导入与模型对比端到端通过：12 条 × 8 秒，同条件余量为 8 / 1 / 4 条。")
    }
}
