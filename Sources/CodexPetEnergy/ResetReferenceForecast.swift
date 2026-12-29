import Foundation

/// Documented display probabilities from /api/forecast; units are 0–100.
/// `probabilities.rounded_24h` / `rounded_48h` are that site's cadence model.
/// `official_signal` is its published Tibo-commitment signal and a documented
/// field to build on; when present the source website shows its score as the
/// headline probability for the committed window, so the app mirrors that
/// value instead of substituting the cadence model.
struct ResetReferenceForecast: Decodable {
    static let pageURL = URL(string: "https://codex-reset.com/zh/")!
    static let endpoint = "https://codex-reset.com/api/forecast"
    // 首页同时统计全局重置和新发的存储重置卡。整组选择，避免跨模型拼接。
    struct Outlook: Decodable {
        let scope: String?
        let updated_at: String?
        let probabilities: Probabilities?
        let time_window: TimeWindow?
        let confidence: String?
    }
    let reset_outlook: Outlook?
    var isJoint: Bool { reset_outlook?.scope == "global_or_new_banked" }
    var modelOdds: Probabilities? { isJoint ? reset_outlook?.probabilities : probabilities }
    var modelWindow: TimeWindow? { isJoint ? reset_outlook?.time_window : time_window }
    var modelUpdatedAt: String? { isJoint ? reset_outlook?.updated_at : updated_at }
    var modelConfidence: String? { isJoint ? reset_outlook?.confidence : confidence }
    let mode: String?
    let updated_at: String?
    let last_reset_at: String?
    let probabilities: Probabilities?
    let confidence: String?
    let official_signal: Signal?
    /// 来源自己发布的「历史常见时段」（本轮样例为 UTC 20–23）。只作参考，
    /// 不是确定重置时刻，也不是倒计时起点。
    let time_window: TimeWindow?
    struct Probabilities: Decodable {
        let rounded_24h: Double?
        let rounded_48h: Double?
        let signal_percent: Double?
    }
    struct Signal: Decodable {
        /// 与 Codex Resets 的 `latest_reset.id` 相同即同一条帖子，不能当成后续完成。
        let tweet_id: String?
        let at: String?
        let signal_type: String?
        let score: Score?
        let window: Window?
        struct Score: Decodable { let value: Double? }
        struct Window: Decodable {
            let label: String?
            let target_at: String?
            let end_at: String?
            let time_zone: String?
        }
    }
    struct TimeWindow: Decodable {
        let start_hour: Int?
        let end_hour: Int?
        let label: String?
        let timezone: String?
    }
}
