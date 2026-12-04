import Foundation

@main
enum VideoPriceImportTests {
    static func main() throws {
        let csv = VideoPriceImport.template
        let header = String(csv.split(separator: "\n")[0])
        let examples = VideoPriceImport.preview("\u{FEFF}" + csv.replacingOccurrences(of: "\n", with: "\r\n"), existing: [])
        precondition(examples.errors.isEmpty && examples.added == 2)
        let repeated = VideoPriceImport.preview(csv, existing: examples.merged)
        precondition(repeated.unchanged == 2 && repeated.changes.isEmpty && repeated.merged == examples.merged)

        let tsv = csv.replacingOccurrences(of: ",", with: "\t").replacingOccurrences(of: "2.5", with: "4.5")
        let updated = VideoPriceImport.preview(tsv, existing: examples.merged)
        precondition(updated.changed == 1 && updated.unchanged == 1 && updated.merged.count == 2)
        precondition(updated.changes.first?.contains("2.5 → 4.5") == true)
        let historical = VideoPriceImport.preview(csv.replacingOccurrences(of: "2026-12-01", with: "2026-12-02"), existing: examples.merged)
        precondition(historical.added == 2 && historical.merged.count == 4)

        let row = "LibTV,\"A, \"\"B\"\"\",720p,second,1.5,,2028-02-29"
        let quoted = VideoPriceImport.preview(header + "\n" + row + "\n" + row, existing: [])
        precondition(quoted.merged.first?.model == "A, \"B\"" && quoted.added == 1 && quoted.unchanged == 1)
        let reordered = "模型,平台,单价,计费方式,分辨率,生效日期,适用秒数\nA,LibTV,3,每秒,720p,2026-12-01,"
        precondition(VideoPriceImport.preview(reordered, existing: []).merged.first?.rate == 3)

        for broken in [
            "未知,A,720p,second,1,,2026-01-01", "LibTV,A,720p,second,inf,,2026-01-01",
            "LibTV,A,720p,second,-1,,2026-01-01", "LibTV,A,720p,second,nan,,2026-01-01",
            "LibTV,A,720p,second,0,,2026-01-01", "LibTV,A,720p,second,1,,2027-02-29",
            "LibTV,A,720p,second,1,,2026-1-01", "LibTV,A,720p,second,1,8,2026-01-01",
            "LibTV,A,720p,clip,1,,2026-01-01", "LibTV,A,720p,clip,1,2.5,2026-01-01",
            "LibTV,A,720p,bad,1,,2026-01-01", "LibTV,\"bad,720p,second,1,,2026-01-01",
            "LibTV,A,720p,second,1", "LibTV,A,720p,second,1,,2026-01-01,extra",
            row.replacingOccurrences(of: "1.5", with: "2")
        ] {
            let invalid = VideoPriceImport.preview(header + "\n" + row + "\n" + broken, existing: examples.merged)
            precondition(!invalid.errors.isEmpty && invalid.merged == examples.merged && invalid.added == 0)
        }
        precondition(!VideoPriceImport.preview(String(repeating: "a", count: VideoPriceImport.maximumInputBytes + 1), existing: []).errors.isEmpty)
        let temp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: temp) }
        let file = temp.appendingPathComponent("video-prices.json")
        let missing = try VideoPriceImport.load(from: file)
        precondition(missing.isEmpty)
        try VideoPriceImport.save(examples.merged, to: file, replacing: missing)
        let saved = try VideoPriceImport.load(from: file)
        precondition(saved == examples.merged)
        try VideoPriceImport.save(updated.merged, to: file, replacing: saved)
        do {
            try VideoPriceImport.save(historical.merged, to: file, replacing: saved)
            preconditionFailure("过期预览应阻止写入")
        } catch {}
        let kept = try VideoPriceImport.load(from: file)
        precondition(kept == updated.merged)
        let corrupt = Data("{bad".utf8)
        try corrupt.write(to: file)
        do {
            try VideoPriceImport.save([], to: file)
            preconditionFailure("原文件损坏时禁止覆盖")
        } catch {}
        let after = try Data(contentsOf: file)
        precondition(after == corrupt)
        print("视频报价导入、冲突预览、保存重读、并发与损坏保护测试通过")
    }
}
