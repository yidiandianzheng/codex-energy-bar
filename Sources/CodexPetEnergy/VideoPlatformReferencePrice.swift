import Foundation

/// Public reference plans for estimates before a personal top-up cost is available.
/// These are dated reference prices. Model quotes follow a separate refresh cycle.
struct VideoPlatformReferencePrice {
    let ratio: VideoCreditConversion
    let label: String
    let sourceURL: URL
    let verifiedOn: String

    /// 第三方聚合页：每日巡检各家上游积分单价，只用于对照官方价目表，不替代官网来源。
    static let crossCheckURL = URL(string: "https://radar.guuguo.top/cn/video-credit-rates.html")!

    static func forPlatform(_ id: String) -> Self? {
        switch id {
        case "libtv":
            return Self(ratio: .init(paidCNY: 4_800, receivedCredits: 72_000),
                        label: "通用积分 · 自定义充值（入门版及以上）",
                        sourceURL: URL(string: "https://www.liblib.tv/")!, verifiedOn: "2026-12-01")
        case "xiaoyunque":
            return Self(ratio: .init(paidCNY: 10, receivedCredits: 131),
                        label: "基础会员包年 · 官网折算",
                        sourceURL: URL(string: "https://www.xiaoyunque.com/pricing")!, verifiedOn: "2026-12-01")
        case "xinpianchang":
            return Self(ratio: .init(paidCNY: 188, receivedCredits: 2_500),
                        label: "超级会员 · 整月会费摊入创作币（含其他权益）",
                        sourceURL: URL(string: "https://vip.xinpianchang.com/?type=svip")!, verifiedOn: "2026-12-01")
        default:
            return nil
        }
    }
}
