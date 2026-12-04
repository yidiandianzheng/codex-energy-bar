import SwiftUI

enum UpgradeSourceCheck {
    static func result(_ reading: VideoPlatformReading?) -> String {
        guard let reading else { return "待判定 · 暂无来源结果" }
        switch reading.state {
        case .loading:
            return "待判定 · 等待首次读取"
        case .unconfigured(let message):
            return "待判定 · " + VideoComputeText.sanitize(message)
        case .failed(let message), .stale(let message):
            return "读取失败 · " + VideoComputeText.sanitize(message)
        case .ok:
            guard let points = reading.balance?.points, points.isFinite, points >= 0 else {
                return "待判定 · 未取得有效余额"
            }
            return "已读 · " + reading.pointsText + " " + reading.balanceUnit
        }
    }
}

struct UpgradeAboutView: View {
    @ObservedObject var store: EnergyStore
    let retest: () -> Void

    private static let releaseNotes: [String] = {
        guard let url = Bundle.main.url(forResource: "ReleaseNotes", withExtension: "txt"),
              let text = try? String(contentsOf: url, encoding: .utf8) else { return [] }
        return text.split(whereSeparator: \.isNewline).map(String.init)
    }()

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 13) {
                Text("算力环").font(EnergyTypography.Detail.title)
                Text(AppVersionInfo.current.aboutText)
                Divider()
                Text("本版改动").font(EnergyTypography.Detail.section)
                if Self.releaseNotes.isEmpty {
                    Text("此构建未附更新摘要。").foregroundStyle(.secondary)
                } else {
                    ForEach(Array(Self.releaseNotes.enumerated()), id: \.offset) { _, note in
                        Text("•  " + note)
                    }
                }
                Divider()
                HStack {
                    Text("历史问题复测").font(EnergyTypography.Detail.section)
                    Spacer()
                    Button(store.isRefreshingVideoCompute ? "读取中…" : "重新读取视频来源", action: retest)
                        .disabled(store.isRefreshingVideoCompute)
                }
                Text("以下为当前进程最近一次来源结果。单次成功仅说明本次读取正常。")
                    .foregroundStyle(.secondary)
                source("BUG-001 · 小云雀积分", store.videoCompute.xiaoyunque)
                source("BUG-002 · 新片场创作币", store.videoCompute.xinpianchang)
                VStack(alignment: .leading, spacing: 3) {
                    Text("BUG-003 · Shotlab 大量输出误报超时").font(EnergyTypography.Detail.label)
                    Text("已于第 112 版通过离线回归并关闭。此项由视频回归脚本独立验证。")
                }
                if let completed = store.videoCompute.generatedAt {
                    Text("视频快照更新于 " + VideoComputeText.dateTime(completed))
                        .font(EnergyTypography.Detail.caption).foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(22)
            .textSelection(.enabled)
        }
    }

    private func source(_ title: String, _ reading: VideoPlatformReading?) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).font(EnergyTypography.Detail.label)
            Text(UpgradeSourceCheck.result(reading))
        }
    }
}
