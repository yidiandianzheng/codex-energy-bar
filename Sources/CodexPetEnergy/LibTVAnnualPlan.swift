import Foundation

/// Public membership offers verified in LibTV’s annual-plan dialog on 2026-12-01.
struct LibTVAnnualPlan: Identifiable {
    let id: String
    let label: String
    let fee: Int
    let monthly: Int
    let months: Int
    let firstThreeMonthlyBonus: Int
    let terms: String

    static let sourceURL = URL(string: "https://www.liblib.tv/")!
    static let standard = Self(id: "standard", label: "标准版", fee: 599, monthly: 1500,
                               months: 12, firstThreeMonthlyBonus: 0, terms: "次年续费 ¥599")
    static let all: [Self] = [
        standard,
        Self(id: "advanced", label: "进阶版", fee: 1799, monthly: 4600,
             months: 12, firstThreeMonthlyBonus: 0, terms: "次年续费 ¥1,799"),
        Self(id: "premium-11700", label: "高级版 11,700/月", fee: 3799, monthly: 11700,
             months: 12, firstThreeMonthlyBonus: 0, terms: "次年续费 ¥3,799"),
        Self(id: "premium-16300", label: "高级版 16,300/月", fee: 4999, monthly: 16300,
             months: 12, firstThreeMonthlyBonus: 1500, terms: "登录领优惠；次年续费 ¥5,099"),
        Self(id: "luxury", label: "豪华版", fee: 7099, monthly: 32800,
             months: 12, firstThreeMonthlyBonus: 5000, terms: "登录领优惠；次年续费 ¥7,399"),
        Self(id: "supreme-50500", label: "至尊版 50,500/月", fee: 10299, monthly: 50500,
             months: 12, firstThreeMonthlyBonus: 10000, terms: "登录领优惠；次年续费 ¥10,999"),
        Self(id: "supreme-50500-renew", label: "至尊版 50,500/月 · 续费", fee: 10999, monthly: 50500,
             months: 12, firstThreeMonthlyBonus: 0, terms: "续费按基础配额"),
        Self(id: "supreme-66000", label: "至尊版 66,000/月", fee: 12999, monthly: 66000,
             months: 13, firstThreeMonthlyBonus: 15000, terms: "登录领优惠；一次付费含赠送 1 个月"),
        Self(id: "supreme-92000", label: "至尊版 92,000/月", fee: 16999, monthly: 92000,
             months: 15, firstThreeMonthlyBonus: 67000, terms: "登录领优惠；一次付费含赠送 3 个月")
    ]

    var ratio: VideoCreditConversion {
        .init(paidCNY: Double(fee), receivedCredits: Double(monthly * 12 + firstThreeMonthlyBonus * 3))
    }

    var details: String {
        let bonus = firstThreeMonthlyBonus == 0 ? "" : "，前 3 个月每月另赠 " + firstThreeMonthlyBonus.formatted()
        let giftNote = months > 12 ? "；赠月配额待核，未计入" : ""
        return "¥" + fee.formatted() + " ÷ " + Int(ratio.receivedCredits).formatted() + " 积分。每月 "
            + monthly.formatted() + " × 12 期" + bonus + "。" + terms + giftNote
            + "。按 31 天内用足估算。"

    }

    static func matching(_ accountTier: String?) -> Self? {
        guard let accountTier else { return nil }
        return all.first { plan in
            guard let tier = plan.label.split(separator: " ").first else { return false }
            return accountTier.contains(tier)
        }
    }
}
