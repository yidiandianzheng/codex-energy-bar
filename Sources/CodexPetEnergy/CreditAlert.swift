import Foundation

/// 判断只使用未舍入的原始数值。明确指定的积分线优先于折算价。
struct CreditAlert: Equatable {
    static let percentLimit = 20
    static let yuanLimit = 50.0
    let threshold: Double
    private let yuanPerPoint: Double?

    init(below threshold: Double) {
        self.threshold = threshold
        self.yuanPerPoint = nil
    }

    init?(paidCNY: Double, points: Double) {
        guard paidCNY.isFinite, paidCNY > 0, points.isFinite, points > 0 else { return nil }
        let rate = paidCNY / points
        let limit = Self.yuanLimit * points / paidCNY
        guard rate.isFinite, rate > 0, limit.isFinite, limit > 0 else { return nil }
        threshold = limit
        yuanPerPoint = rate
    }

    /// 参考 2026-12-20 核对的个人增购包或订阅基础额，来源见使用说明。
    static func account(_ id: String) -> Self? {
        switch id {
        case "workbuddy", "trae": return Self(paidCNY: 50, points: 1_000)
        case "dumate": return Self(paidCNY: 10, points: 5_000)
        case "qwenwork": return Self(paidCNY: 28, points: 500)
        case "qoder": return Self(paidCNY: 59, points: 2_000)
        case "workbuddyintl": return Self(paidCNY: 2 * 7.1, points: 100)
        default: return nil
        }
    }

    static func lowPercent(_ percent: Int?) -> Bool {
        guard let percent else { return false }
        return (0..<percentLimit).contains(percent)
    }

    func isLow(_ amount: Double?) -> Bool {
        guard let amount, amount.isFinite else { return false }
        return amount >= 0 && amount < threshold
    }

    func estimate(_ amount: Double?) -> Double? {
        guard let yuanPerPoint, let amount, amount.isFinite, amount >= 0 else { return nil }
        let value = amount * yuanPerPoint
        return value.isFinite ? value : nil
    }

    func estimateText(_ amount: Double?) -> String? {
        guard let value = estimate(amount) else { return nil }
        let text = isLow(amount) && value >= 49.995 ? "不足 ¥50" : String(format: "约 ¥%.2f", value)
        return "参考折算 " + text + "，低于 ¥50 标红"
    }

    /// 当紧凑显示刚好进位到提醒线，避免把实际低余额画成达到阈值。
    func display(_ text: String, amount: Double?) -> String {
        guard let amount, amount.isFinite, amount >= 0 else { return text }
        let plain = text.replacingOccurrences(of: ",", with: "")
        let scaled = plain.last == "K"
        guard let value = Double(scaled ? String(plain.dropLast()) : plain) else { return text }
        let shown = value * (scaled ? 1_000 : 1)
        if isLow(amount), shown >= threshold { return "<" + text }
        if !isLow(amount), shown < threshold { return ">" + text }
        return text
    }
}
