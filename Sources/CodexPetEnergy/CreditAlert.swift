/// 账户和视频平台共用的剩余积分提醒线。
enum CreditAlert {
    static let threshold = 300.0

    static func isLow(_ amount: Double?) -> Bool {
        guard let amount, amount.isFinite else { return false }
        return amount >= 0 && amount < threshold
    }

    /// 格式化时刚好进位到提醒线，仍向用户显示真实值位于线下。
    static func display(_ text: String, amount: Double?) -> String {
        guard isLow(amount), Double(text) == threshold else { return text }
        return "<\(Int(threshold))"
    }
}
